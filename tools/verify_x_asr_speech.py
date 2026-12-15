"""Compare streaming greedy transcripts from original ONNX and FP16 MNN.

Uses the same Kaldi Fbank settings and one-symbol-per-frame greedy search
as sherpa-onnx. This is a parity check, not an accuracy benchmark.
"""
import argparse
import json
from pathlib import Path
import wave

from convert_x_asr_fp16 import MNN, np, ort
import kaldi_native_fbank as knf


class Graph:
    def __init__(self, path, mnn):
        self.mnn = mnn
        if mnn:
            self.engine = MNN.Interpreter(str(path))
            self.session = self.engine.createSession({'numThread': 2, 'precision': 'high'})
            self.shapes = None
        else:
            options = ort.SessionOptions()
            options.intra_op_num_threads = 2
            self.session = ort.InferenceSession(str(path), options, providers=['CPUExecutionProvider'])

    def run(self, feeds):
        if not self.mnn:
            return dict(zip((x.name for x in self.session.get_outputs()), self.session.run(None, feeds)))
        shapes = {name: value.shape for name, value in feeds.items()}
        if self.shapes != shapes:
            for name, shape in shapes.items():
                self.engine.resizeTensor(self.engine.getSessionInput(self.session, name), shape)
            self.engine.resizeSession(self.session)
            self.shapes = shapes
        for name, value in feeds.items():
            integer = value.dtype.kind in 'iu'
            host = MNN.Tensor(value.shape, MNN.Halide_Type_Int if integer else MNN.Halide_Type_Float,
                              value.astype(np.int32 if integer else np.float32), MNN.Tensor_DimensionType_Caffe)
            self.engine.getSessionInput(self.session, name).copyFrom(host)
        if self.engine.runSession(self.session) != 0:
            raise RuntimeError('MNN inference failed')
        result = {}
        for name, tensor in self.engine.getSessionOutputAll(self.session).items():
            host = MNN.Tensor(tensor.getShape(), tensor.getDataType(), MNN.Tensor_DimensionType_Caffe)
            tensor.copyToHostTensor(host)
            result[name] = np.asarray(host.getData()).reshape(tensor.getShape()).copy()
        return result


def features(path):
    with wave.open(str(path)) as source:
        if (source.getframerate(), source.getnchannels(), source.getsampwidth()) != (16000, 1, 2):
            raise ValueError('Expected mono 16 kHz PCM16 WAV')
        samples = np.frombuffer(source.readframes(source.getnframes()), dtype='<i2').astype(np.float32) / 32768
    options = knf.FbankOptions()
    options.frame_opts.dither = 0
    options.frame_opts.snip_edges = False
    options.mel_opts.num_bins = 80
    options.mel_opts.high_freq = -400
    fbank = knf.OnlineFbank(options)
    fbank.accept_waveform(16000, np.concatenate((samples, np.zeros(4800, dtype=np.float32))).tolist())
    fbank.input_finished()
    return np.stack([fbank.get_frame(i) for i in range(fbank.num_frames_ready)])


def transcribe(graphs, inputs, frames):
    encoder, decoder, joiner = graphs
    cache = {item.name: np.zeros(tuple(d if isinstance(d, int) else 1 for d in item.shape),
                                dtype=np.int64 if item.type == 'tensor(int64)' else np.float32)
             for item in inputs if item.name != 'x'}
    tokens = [-1, 0]
    decoder_out = next(iter(decoder.run({'y': np.array([tokens], dtype=np.int64)}).values()))
    for offset in range(0, len(frames) - 28, 16):
        outputs = encoder.run({'x': frames[offset:offset + 29][None].astype(np.float32), **cache})
        cache = {name[4:]: value for name, value in outputs.items() if name.startswith('new_')}
        for frame in outputs['encoder_out'][0]:
            logits = next(iter(joiner.run({'encoder_out': frame[None].astype(np.float32),
                                           'decoder_out': decoder_out.astype(np.float32)}).values()))
            token = int(np.argmax(logits))
            if token != 0:
                tokens.append(token)
                decoder_out = next(iter(decoder.run({'y': np.array([tokens[-2:]], dtype=np.int64)}).values()))
    return tokens[2:]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('wavs', type=Path, nargs='+')
    parser.add_argument('--source', type=Path, default=Path('work/models/x_asr'))
    parser.add_argument('--fp16', '--mnn-dir', dest='fp16', type=Path, default=Path('work/x_asr_mnn/fp16'))
    parser.add_argument('--report', type=Path, help='Write the parity report outside the model directory')
    args = parser.parse_args()
    report_path = args.report or (args.fp16 / 'speech-parity.json')
    report_path.parent.mkdir(parents=True, exist_ok=True)
    report_path.unlink(missing_ok=True)
    audio = [features(path) for path in args.wavs]
    transcripts = {}
    for mnn in (False, True):
        folder, extension = (args.fp16, 'mnn') if mnn else (args.source, 'onnx')
        graphs = [Graph(folder / f'{name}-160ms.{extension}', mnn) for name in ('encoder', 'decoder', 'joiner')]
        if not mnn:
            inputs = graphs[0].session.get_inputs()
        transcripts[extension] = [transcribe(graphs, inputs, frames) for frames in audio]
        del graphs
    symbols = {}
    for line in (args.source / 'tokens.txt').read_text(encoding='utf-8').splitlines():
        token, index = line.rsplit(' ', 1)
        symbols[int(index)] = token
    def text(ids):
        return ''.join(symbols[token] for token in ids).replace('\u2581', ' ').strip()
    results = [{'wav': str(path), 'onnx': text(a), 'mnn': text(b), 'tokens_identical': a == b}
               for path, a, b in zip(args.wavs, transcripts['onnx'], transcripts['mnn'])]
    report = {'runtime_precision': 'high (MNN session config)', 'note': 'Parity only; no labeled accuracy or Android performance claim.',
              'results': results}
    report_path.write_text(json.dumps(report, ensure_ascii=False, indent=2), encoding='utf-8')
    for item in results:
        print(json.dumps(item, ensure_ascii=False), flush=True)
    if not all(item['tokens_identical'] for item in results):
        raise SystemExit('Transcript differences require review; see speech-parity.json')


if __name__ == '__main__':
    main()
