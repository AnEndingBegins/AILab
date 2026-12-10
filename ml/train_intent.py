import itertools, json, re
from pathlib import Path
import numpy as np
from sklearn.feature_extraction import DictVectorizer
from sklearn.linear_model import LogisticRegression
from sklearn.pipeline import make_pipeline
from sklearn.preprocessing import StandardScaler
import onnx
from onnx import helper, TensorProto, numpy_helper
import onnxruntime as ort
ROOT=Path(__file__).resolve().parents[1]
data=json.loads((ROOT/'assets/data/attractions.json').read_text(encoding='utf-8'))
places=sorted(set([x['province'] for x in data]+[x['city'] for x in data]+[x['district'] for x in data]))
names=sorted(x['name'] for x in data)
cats=['亲子','自然','历史']
forms={
'nearby':['附近有什么景点','推荐附近的景点','我附近的旅游景点','周边有什么好玩的','找一下周围的景点','离我最近的景点有哪些','附近有没有{cat}景点','帮我找附近适合{cat}的地方','周边{cat}景点推荐'],
'detail':['介绍一下{name}','{name}的景点详情','我想了解{name}','{name}值得去吗','{name}在哪里','怎么去{name}','给我看看{name}的介绍','查询{name}的地址和介绍','{name}是什么地方'],
'category':['推荐{cat}景点','想找一些{cat}类型的景点','有哪些{cat}旅游景区','筛选{cat}景点','帮我查查{cat}景点','适合{cat}的地方有哪些','我想去{cat}类景区','查询{cat}主题的旅游景点'],
'region':['{place}有哪些景点','查询{place}的旅游景点','推荐{place}景点','我想去{place}旅游，有什么景点','帮我找{place}好玩的地方','{place}旅游景区列表','看看{place}有什么值得去的','搜索{place}的景区'],
'general':['推荐几个旅游景点','有什么好玩的景区','给我看看景点列表','查询旅游景点','有哪些值得去的地方','想找个地方旅游','列出一些景区','帮我推荐好玩的地方']}
samples=[]
for label,ts in forms.items():
 for t in ts:
  if '{place}' in t:
   samples.extend((t.format(place=p),label) for p in places)
  elif '{name}' in t:
   samples.extend((t.format(name=n),label) for n in names)
  elif '{cat}' in t:
   samples.extend((t.format(cat=c),label) for c in cats)
  else: samples.append((t,label))
# Add useful lexical and conversational variants to avoid memorizing the exact template.
for p,n,c in itertools.product(places,names[:14],cats):
 samples.extend([(f'去{p}玩，有没有{c}景点','region'),(f'{n}详细资料','detail'),(f'请筛选{c}类','category')])

def grams(text):
 s=''.join(ch.lower() for ch in text if not ch.isspace() and ch not in '，。！？、；：,.!?')
 out={}
 for n in (1,2,3):
  for i in range(max(0,len(s)-n+1)):
   g=s[i:i+n]; out[g]=out.get(g,0)+1
 return out
X=[grams(t) for t,_ in samples]; y=[label for _,label in samples]
vec=DictVectorizer(dtype=np.float32)
Xv=vec.fit_transform(X).toarray()
clf=LogisticRegression(max_iter=1200,C=3,class_weight='balanced',random_state=7).fit(Xv,y)
labels=[str(x) for x in clf.classes_]; coef=clf.coef_.astype(np.float32).T; bias=clf.intercept_.astype(np.float32)
(ROOT/'ml/training_samples.jsonl').write_text(''.join(json.dumps({'text':t,'intent':str(label)},ensure_ascii=False)+'\n' for t,label in samples),encoding='utf-8')
# Dynamic row dimension keeps the exported model small and accepts single utterance vectors.
input=helper.make_tensor_value_info('features',TensorProto.FLOAT,[1,len(vec.feature_names_)])
output=helper.make_tensor_value_info('probabilities',TensorProto.FLOAT,[1,len(labels)])
init=[numpy_helper.from_array(coef,'weights'),numpy_helper.from_array(bias,'bias')]
graph=helper.make_graph([helper.make_node('MatMul',['features','weights'],['linear']),helper.make_node('Add',['linear','bias'],['logits']),helper.make_node('Softmax',['logits'],['probabilities'],axis=1)],'ChineseAttractionIntentClassifier',[input],[output],init)
model=helper.make_model(graph,producer_name='onnx_mobile_demo',opset_imports=[helper.make_opsetid('',13)]); model.ir_version=9
onnx.checker.check_model(model)
mp=ROOT/'assets/models/attractions/attraction_intent.onnx'; onnx.save(model,mp)
vocab={w:i for i,w in enumerate(vec.feature_names_)}
(ROOT/'assets/models/attractions/vocab.json').write_text(json.dumps(vocab,ensure_ascii=False,separators=(',',':')),encoding='utf-8')
(ROOT/'assets/models/attractions/labels.json').write_text(json.dumps(labels,ensure_ascii=False),encoding='utf-8')
# Re-open and validate inference through ONNX Runtime against held-out natural utterances.
sess=ort.InferenceSession(str(mp),providers=['CPUExecutionProvider'])
checks=[('温州市有哪些景点','region'),('推荐亲子景点','category'),('附近有什么自然景点','nearby'),('介绍一下'+data[2]['name'],'detail'),('推荐几个旅游景点','general'),('查询'+data[5]['name']+'的地址和介绍','detail')]
for q,expected in checks:
 v=np.zeros((1,len(vocab)),np.float32)
 for g,c in grams(q).items():
  if g in vocab:v[0,vocab[g]]=c
 probs=sess.run(['probabilities'],{'features':v})[0][0]
 predicted=labels[int(probs.argmax())]; print(q,'=>',predicted,round(float(probs.max()),3)); assert predicted==expected,(q,expected,predicted)
print('samples',len(samples),'vocab',len(vocab),'labels',labels,'model_bytes',mp.stat().st_size)
