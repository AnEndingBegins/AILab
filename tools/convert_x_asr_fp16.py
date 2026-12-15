"""Convert the pinned deployment graphs and check MNN against ONNX Runtime.

Requires MNN==3.6.2, onnx and onnxruntime. This tool runs on the developer
machine; the mobile application never downloads or converts models.
"""
import argparse
import hashlib
import json
from pathlib import Path
import subprocess
import sys

# Prefer the optional venv-local MSVC runtime over old system DLLs on Windows.
_runtime_dlls = []
if sys.platform == 'win32':
    import ctypes
    for name in ('vcruntime140.dll', 'vcruntime140_1.dll', 'msvcp140.dll',
                 'msvcp140_1.dll', 'msvcp140_2.dll'):
        library = Path(sys.prefix) / 'Scripts' / name
        if library.is_file():
            _runtime_dlls.append(ctypes.WinDLL(str(library)))

import numpy as np
import onnx
import onnxruntime as ort
import MNN


def verify(source, target, steps=8):
    options = ort.SessionOptions()
    options.intra_op_num_threads = 2
    reference = ort.InferenceSession(str(source), options, providers=['CPUExecutionProvider'])
    engine = MNN.Interpreter(str(target))
    session = engine.createSession({'numThread': 2, 'precision': 'high'})
    rng = np.random.default_rng(20261215)
    feeds = {}
    for item in reference.get_inputs():
        shape = tuple(d if isinstance(d, int) else 1 for d in item.shape)
        dtype = np.int64 if item.type == 'tensor(int64)' else np.float32
        value = np.zeros(shape, dtype=dtype)
        if item.name in ('x', 'encoder_out', 'decoder_out'):
            value = rng.normal(0, .1, shape).astype(dtype)
        feeds[item.name] = value
        tensor = engine.getSessionInput(session, item.name)
        engine.resizeTensor(tensor, shape)
    engine.resizeSession(session)
    for name, value in feeds.items():
        # MNN stores ONNX integer indices/cache counters as int32.
        integer = value.dtype == np.int64
        host = MNN.Tensor(value.shape, MNN.Halide_Type_Int if integer else MNN.Halide_Type_Float,
                          value.astype(np.int32 if integer else np.float32), MNN.Tensor_DimensionType_Caffe)
        engine.getSessionInput(session, name).copyFrom(host)
    actual_feeds = {name: value.copy() for name, value in feeds.items()}
    errors = {}
    # The two runtimes feed back their OWN caches, exposing accumulated drift.
    for step in range(steps):
        for name in ('x', 'encoder_out', 'decoder_out'):
            if name in feeds:
                value = rng.normal(0, .1, feeds[name].shape).astype(np.float32)
                feeds[name] = value
                actual_feeds[name] = value.copy()
        if 'y' in feeds:
            value = np.array([[-1, 0]] if step == 0 else rng.integers(0, 5000, (1, 2)), dtype=np.int64)
            feeds['y'] = value
            actual_feeds['y'] = value.copy()
        for name, value in actual_feeds.items():
            integer = value.dtype.kind in 'iu'
            host = MNN.Tensor(value.shape, MNN.Halide_Type_Int if integer else MNN.Halide_Type_Float,
                              value.astype(np.int32 if integer else np.float32), MNN.Tensor_DimensionType_Caffe)
            engine.getSessionInput(session, name).copyFrom(host)
        expected = reference.run(None, feeds)
        if engine.runSession(session) != 0:
            raise RuntimeError(f'MNN inference failed at step {step}')
        for item, value in zip(reference.get_outputs(), expected):
            tensor = engine.getSessionOutput(session, item.name)
            host = MNN.Tensor(tensor.getShape(), tensor.getDataType(), MNN.Tensor_DimensionType_Caffe)
            tensor.copyToHostTensor(host)
            actual = np.asarray(host.getData()).reshape(tensor.getShape())
            if actual.shape != value.shape or not np.isfinite(actual).all() or not np.isfinite(value).all():
                raise RuntimeError(f'{item.name}: invalid output {actual.shape}, expected {value.shape}')
            delta = np.abs(actual.astype(np.float64) - value)
            scaled = float(delta.max() / max(1., float(np.abs(value).max())))
            previous = errors.setdefault(item.name, {'name': item.name, 'max_absolute_error': 0., 'scaled_error': 0.})
            previous['max_absolute_error'] = max(previous['max_absolute_error'], float(delta.max()))
            previous['scaled_error'] = max(previous['scaled_error'], scaled)
            if scaled > .03 or (value.dtype.kind in 'iu' and not np.array_equal(actual, value)):
                raise RuntimeError(f'{item.name}: FP16 error {scaled:.6f} at step {step} exceeds tolerance')
            if item.name.startswith('new_'):
                input_name = item.name[4:]
                if input_name not in feeds:
                    raise RuntimeError(f'Unknown streaming cache: {item.name}')
                feeds[input_name] = value.copy()
                actual_feeds[input_name] = actual.copy()
    return list(errors.values())


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--source', type=Path, default=Path('work/models/x_asr'))
    parser.add_argument('--output', type=Path, default=Path('work/x_asr_mnn/fp16'))
    parser.add_argument('--verify-only', action='store_true', help='Check existing MNN files without reconverting')
    args = parser.parse_args()
    args.output.mkdir(parents=True, exist_ok=True)
    # Never leave a previous success report after an interrupted/failed run.
    (args.output / 'validation.json').unlink(missing_ok=True)
    report = {'format': 'MNN FP16 storage', 'runtime': '3.6.2', 'validated_for_app': False, 'models': []}
    for name in ('encoder', 'decoder', 'joiner'):
        source = args.source / f'{name}-160ms.onnx'
        target = args.output / f'{name}-160ms.mnn'
        graph = onnx.load(str(source))
        onnx.checker.check_model(graph)
        if graph.training_info or any(n.op_type in ('Dropout', 'Adam', 'Adagrad', 'Momentum') for n in graph.graph.node):
            raise RuntimeError('Expected an inference-only ONNX export')
        metadata = {p.key: p.value for p in graph.metadata_props}
        del graph
        if not args.verify_only:
            result = subprocess.run([sys.executable, '-m', 'MNN.tools.mnnconvert', '-f', 'ONNX',
                                     '--modelFile', str(source), '--MNNModel', str(target), '--fp16',
                                     '--bizCode', 'AILab-X-ASR'], capture_output=True, text=True)
            (args.output / f'{name}.conversion.log').write_text(result.stdout + result.stderr, encoding='utf-8')
            # The Windows Python converter exits 1 even after writing a valid model.
            if 'Converted Success!' not in result.stdout or not target.is_file():
                raise RuntimeError(f'{name}: converter failed; see conversion log')
        errors = verify(source, target)
        with target.open('rb') as stream:
            digest = hashlib.file_digest(stream, 'sha256').hexdigest()
        report['models'].append({'name': name, 'source_bytes': source.stat().st_size,
                                'fp16_bytes': target.stat().st_size, 'sha256': digest,
                                'onnx_metadata': metadata, 'validation_steps': 8, 'outputs': errors})
        print(f'{name}: {target.stat().st_size / 1024**2:.1f} MiB; 8-step numerical check passed', flush=True)
    report['note'] = 'Synthetic inputs only. Speech accuracy and Android streaming integration still required.'
    (args.output / 'validation.json').write_text(json.dumps(report, indent=2), encoding='utf-8')


if __name__ == '__main__':
    main()
