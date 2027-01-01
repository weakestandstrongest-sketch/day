import sys,subprocess,torch
from lm import LM
m=LM(sys.argv[1],5,1e4,1,1.);torch.set_grad_enabled(False)
C="15日に横浜市内で行われたプロボクシング世界タイトル戦は、判定を巡り陣営から抗議が出ていた。日本ボクシングコミッションは映像の再検証を終えた。16日午前に"
T=[C[-n:]+w for n in (60,40,20) for w in ("結果を公式に","結果を硬式に","結果を口式に")]
o=subprocess.run([sys.argv[2],sys.argv[3]],input=' '.join(' '.join('%x'%ord(c) for c in t)+' 0' for t in T),capture_output=True,text=True).stdout.split('\n')
for t,l in zip(T,o):
    i=torch.tensor([[2]+[m.voc.get(c,1) for c in t]]);p=m(i)[0,:-1].log_softmax(-1).gather(-1,i[0,1:,None])[:,0]
    print('CMP',t);print('CMP py',' '.join('%.2f'%x for x in p),'= %.3f'%p.sum());print('CMP C ',l)
