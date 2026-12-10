// ignore_for_file: avoid_print
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:onnx_runtime_dart/onnx_runtime_dart.dart';

void main() {
  final root = Directory.current;
  final vocab = (jsonDecode(File('${root.path}/assets/models/attractions/vocab.json').readAsStringSync()) as Map<String, dynamic>).map((k,v)=>MapEntry(k,v as int));
  final labels = (jsonDecode(File('${root.path}/assets/models/attractions/labels.json').readAsStringSync()) as List<dynamic>).cast<String>();
  final model=OnnxModel.fromBytes(File('${root.path}/assets/models/attractions/attraction_intent.onnx').readAsBytesSync());
  final cases=<String,String>{'温州市有哪些景点':'region','推荐亲子景点':'category','附近有什么自然景点':'nearby','介绍一下温州南塘文化旅游区':'detail','推荐几个旅游景点':'general','查询楠溪江风景名胜区的地址和介绍':'detail'};
  for(final entry in cases.entries){
    final features=Float32List(vocab.length); final chars=entry.key.runes.toList();
    for(var n=1;n<=3;n++){for(var i=0;i+n<=chars.length;i++){final idx=vocab[String.fromCharCodes(chars.sublist(i,i+n))];if(idx!=null)features[idx]++;}}
    final probs=model.run({'features':Tensor.float(features,[1,features.length])},['probabilities'])['probabilities']!.asFloatList();
    var best=0;for(var i=1;i<probs.length;i++){if(probs[i]>probs[best])best=i;}
    final predicted=labels[best]; print('${entry.key} -> $predicted (${probs[best].toStringAsFixed(3)})');
    if(predicted!=entry.value)throw StateError('Expected ${entry.value}, got $predicted');
  }
  model.dispose();
  print('Flutter Dart ONNX runtime inference passed for ${cases.length} utterances.');
}
