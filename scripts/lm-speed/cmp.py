import sys,subprocess,torch
from lm import LM
m=LM(sys.argv[1],5,1e4,1,1.);torch.set_grad_enabled(False)
T=["会議の結果を公式に発表した。","会議の結果を口式に発表した。","会議の再検証を終えた。16日午前に結果を公式に","会議の再検証を終えた。16日午前に結果を口式に","きのうは朝から雨だったので、駅前の喫茶店でずっと本を読んでいました。夕方にはやんだので、川ぞいを歩いて帰りました。この前借りた本を返すのを忘れていた"]
o=subprocess.run([sys.argv[2],sys.argv[3]],input=' '.join(' '.join('%x'%ord(c) for c in t)+' 0' for t in T),capture_output=True,text=True).stdout.split('\n')
for t,l in zip(T,o):
    i=torch.tensor([[2]+[m.voc.get(c,1) for c in t]]);p=m(i)[0,:-1].log_softmax(-1).gather(-1,i[0,1:,None])[:,0]
    print('CMP',t);print('CMP py',' '.join('%.2f'%x for x in p),'= %.3f'%p.sum());print('CMP C ',l)
