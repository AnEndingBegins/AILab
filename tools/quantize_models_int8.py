"""Build an isolated INT8 deployment bundle for MOSS TTS/codec and X-ASR.

MOSS uses ONNX Runtime dynamic weight quantization. X-ASR uses MNN 8-bit
weight quantization (no calibration corpus required). Source bundle is untouched.
"""
import argparse
import ctypes
import hashlib
import json
import struct
import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
if sys.platform == "win32":
    for name in ("vcruntime140.dll", "vcruntime140_1.dll", "msvcp140.dll", "msvcp140_1.dll", "msvcp140_2.dll"):
        dll = Path(sys.prefix) / "Scripts" / name
        if dll.is_file():
            ctypes.WinDLL(str(dll))

import onnx
import onnxruntime as ort
from onnxruntime.quantization import QuantType, quantize_dynamic
from onnx import external_data_helper, numpy_helper


def sha256(path):
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(block)
    return digest.hexdigest()


def copy_tree(source, target):
    if target.exists():
        shutil.rmtree(target)
    shutil.copytree(source, target)


def pool_onnx_weights(graphs, pool_path, location):
    """Move large initializers to one content-deduplicated external data file."""
    pool_path.parent.mkdir(parents=True, exist_ok=True)
    offsets = {}
    with pool_path.open("wb", buffering=0) as pool:
        for graph_path in graphs:
            model = onnx.load(str(graph_path), load_external_data=True)
            for tensor in model.graph.initializer:
                if tensor.raw_data:
                    payload = tensor.raw_data
                else:
                    payload = numpy_helper.to_array(tensor).tobytes(order="C")
                if len(payload) < 4096:
                    continue
                key = (tensor.data_type, tuple(tensor.dims), hashlib.sha256(payload).digest())
                if key not in offsets:
                    offset = pool.tell()
                    pool.write(payload)
                    offsets[key] = (offset, len(payload))
                offset, length = offsets[key]
                tensor.raw_data = payload
                for field in ("float_data", "int32_data", "string_data", "int64_data", "name", "double_data", "uint64_data"):
                    if field != "name":
                        tensor.ClearField(field)
                external_data_helper.set_external_data(tensor, location=location, offset=offset, length=length)
                tensor.raw_data = b""
            graph_path.write_bytes(model.SerializeToString())
            onnx.checker.check_model(str(graph_path))
            del model
    return pool_path.stat().st_size


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source", type=Path, default=ROOT / "work/models-fp16")
    parser.add_argument("--output", type=Path, default=ROOT / "work/models-int8/deployment")
    parser.add_argument("--skip-x-asr", action="store_true")
    parser.add_argument("--skip-moss", action="store_true")
    args = parser.parse_args()
    src = args.source.resolve()
    out = args.output.resolve()
    if src == out or src in out.parents or out in src.parents:
        raise SystemExit("Source and output must be separate, non-nested directories")
    if not src.is_dir():
        raise SystemExit(f"Missing source model bundle: {src}")
    out.mkdir(parents=True, exist_ok=True)
    reports = []

    # Static assets and unrelated model files remain bit-identical.
    for name in ("pocket", "live2d"):
        copy_tree(src / name, out / name)

    if not args.skip_moss:
        moss_src = src / "moss"
        moss_out = out / "moss"
        if moss_out.exists():
            shutil.rmtree(moss_out)
        tts_dir_name = "MOSS-TTS-Nano-100M-ONNX"
        codec_dir_name = "MOSS-Audio-Tokenizer-Nano-ONNX"
        tts_source = moss_src / tts_dir_name
        codec_source = moss_src / codec_dir_name
        tts_dir = moss_out / tts_dir_name
        tts_dir.mkdir(parents=True)
        for item in tts_source.iterdir():
            if item.is_file() and item.suffix not in (".data", ".onnx"):
                shutil.copy2(item, tts_dir / item.name)
        shutil.copy2(codec_source / "codec_browser_onnx_meta.json", tts_dir / "codec_browser_onnx_meta.json")
        browser_manifest = json.loads((tts_dir / "browser_poc_manifest.json").read_text(encoding="utf-8"))
        browser_manifest["model_files"]["codec_meta"] = "codec_browser_onnx_meta.json"
        (tts_dir / "browser_poc_manifest.json").write_text(json.dumps(browser_manifest, ensure_ascii=False, indent=2), encoding="utf-8")
        graphs = [
            ("MOSS-TTS-Nano-100M-ONNX", "moss_tts_prefill.onnx"),
            ("MOSS-TTS-Nano-100M-ONNX", "moss_tts_decode_step.onnx"),
            ("MOSS-TTS-Nano-100M-ONNX", "moss_tts_local_fixed_sampled_frame.onnx"),
            ("MOSS-Audio-Tokenizer-Nano-ONNX", "moss_audio_tokenizer_decode_full.onnx"),
            ("MOSS-Audio-Tokenizer-Nano-ONNX", "moss_audio_tokenizer_decode_step.onnx"),
        ]
        for relative_dir, filename in graphs:
            source_dir = tts_source if relative_dir == tts_dir_name else codec_source
            source = source_dir / filename
            target = tts_dir / filename
            onnx.checker.check_model(str(source))
            graph = onnx.load(str(source), load_external_data=False)
            external_locations = {entry.value for tensor in graph.graph.initializer for entry in tensor.external_data if entry.key == "location"}
            source_bytes = source.stat().st_size + sum((source.parent / location).stat().st_size for location in external_locations)
            del graph
            quantize_dynamic(
                str(source), str(target), weight_type=QuantType.QInt8,
                per_channel=True, op_types_to_quantize=["MatMul", "Gemm"],
            )
            quantized = onnx.load(str(target), load_external_data=False)
            onnx.checker.check_model(quantized)
            ops = {node.op_type for node in quantized.graph.node}
            if "DynamicQuantizeLinear" not in ops or not ("MatMulInteger" in ops or "QLinearMatMul" in ops):
                raise RuntimeError(f"{filename}: no INT8 MatMul path was produced; ops={sorted(ops)}")
            del quantized
            # Load with the same ONNX Runtime CPU EP family used by the Android app.
            options = ort.SessionOptions()
            options.intra_op_num_threads = 1
            options.inter_op_num_threads = 1
            session = ort.InferenceSession(str(target), options, providers=["CPUExecutionProvider"])
            input_names = [item.name for item in session.get_inputs()]
            output_names = [item.name for item in session.get_outputs()]
            session = None
            reports.append({
                "module": "MOSS TTS/audio decoder", "graph": filename,
                "source_bytes": source_bytes,
                "int8_bytes": target.stat().st_size, "sha256": sha256(target),
                "runtime_session_load": "passed", "inputs": input_names, "outputs": output_names,
                "operators": sorted(ops),
            })
            print(f"MOSS {filename}: {target.stat().st_size / 1024**2:.1f} MiB; ORT CPU session loaded", flush=True)

        moss_graphs = [tts_dir / filename for _, filename in graphs]
        shared_pool = tts_dir / "moss_int8_shared.data"
        pool_bytes = pool_onnx_weights(moss_graphs, shared_pool, "moss_int8_shared.data")
        for graph_path in moss_graphs:
            options = ort.SessionOptions()
            options.intra_op_num_threads = 1
            options.inter_op_num_threads = 1
            ort.InferenceSession(str(graph_path), options, providers=["CPUExecutionProvider"])
        for item in reports:
            if item["module"] == "MOSS TTS/audio decoder":
                graph_path = tts_dir / item["graph"]
                item["int8_bytes"] = graph_path.stat().st_size
                item["sha256"] = sha256(graph_path)
                item["shared_weight_pool"] = "moss/MOSS-TTS-Nano-100M-ONNX/moss_int8_shared.data"
                item["shared_weight_pool_bytes"] = pool_bytes
                item["runtime_session_load"] = "passed after external weight pooling"
        print(f"MOSS shared INT8 initializer pool: {pool_bytes / 1024**2:.1f} MiB; all five sessions reloaded", flush=True)

    if not args.skip_x_asr:
        source_dir = ROOT / "work/models/x_asr"
        target_dir = out / "x_asr"
        target_dir.mkdir(parents=True, exist_ok=True)
        shutil.copy2(source_dir / "tokens.txt", target_dir / "tokens.txt")
        python = ROOT / "work/asr-convert-env/Scripts/python.exe"
        if not python.is_file():
            python = Path(sys.executable)
        for name in ("encoder", "decoder", "joiner"):
            source = source_dir / f"{name}-160ms.onnx"
            target = target_dir / f"{name}-160ms.mnn"
            command = [str(python), "-m", "MNN.tools.mnnconvert", "-f", "ONNX",
                       "--modelFile", str(source), "--MNNModel", str(target),
                       "--weightQuantBits", "8", "--bizCode", "AILab-X-ASR-INT8"]
            result = subprocess.run(command, capture_output=True, text=True)
            log_dir = out.parent / "logs"
            log_dir.mkdir(parents=True, exist_ok=True)
            log = log_dir / f"{name}.conversion.log"
            log.write_text(result.stdout + result.stderr, encoding="utf-8")
            if "Converted Success!" not in result.stdout or not target.is_file():
                raise RuntimeError(f"{name}: MNN int8 conversion failed; see {log}")
            reports.append({
                "module": "X-ASR", "graph": target.name,
                "source_bytes": source.stat().st_size, "int8_bytes": target.stat().st_size,
                "sha256": sha256(target), "conversion": "MNN weightQuantBits=8",
                "runtime_validation": "pending speech parity and Android device load",
            })
            print(f"X-ASR {target.name}: {target.stat().st_size / 1024**2:.1f} MiB", flush=True)

    for log in (out / "x_asr").glob("*.conversion.log"):
        log.unlink()
    inventory = []
    for file in sorted(out.rglob("*")):
        if file.is_file() and file.name != "manifest.json":
            inventory.append({
                "path": file.relative_to(out).as_posix(), "size": file.stat().st_size,
                "sha256": sha256(file),
            })
    module_bytes = {}
    for item in inventory:
        module = item["path"].split("/", 1)[0]
        module_bytes[module] = module_bytes.get(module, 0) + item["size"]
    source_total = sum(file.stat().st_size for file in src.rglob("*") if file.is_file() and file.name != "manifest.json")
    int8_total = sum(item["size"] for item in inventory)
    manifest = {
        "version": 1,
        "quantization": {
            "moss": "ONNX Runtime dynamic QInt8 weights per-channel for MatMul/Gemm",
            "x_asr": "MNN 3.6.2 weightQuantBits=8; weight storage quantized, runtime activation precision follows MNN session config",
        },
        "validated_for_app": False,
        "size_summary": {
            "source_bundle_bytes": source_total,
            "int8_bundle_bytes": int8_total,
            "reduction_percent": round((1 - int8_total / source_total) * 100, 2),
            "int8_bytes_by_module": module_bytes,
        },
        "files": inventory,
        "conversion_report": reports,
        "limitations": [
            "MOSS graphs passed ONNX checker and ONNX Runtime CPU session creation; full speech quality/performance parity remains to be tested on Android.",
            "X-ASR MNN 8-bit conversion is weight-only, not calibrated full-integer activation quantization.",
            "Quantized deployment bundle is separate from the Android APK; this script does not alter app packaging.",
        ],
    }
    (out / "manifest.json").write_text(json.dumps(manifest, ensure_ascii=False, indent=2), encoding="utf-8")
    total = sum(item["size"] for item in inventory)
    print(f"Bundle: {out} ({total / 1024**2:.1f} MiB, {len(inventory)} files; source {source_total / 1024**2:.1f} MiB; reduction {manifest['size_summary']['reduction_percent']}%)", flush=True)


if __name__ == "__main__":
    main()

