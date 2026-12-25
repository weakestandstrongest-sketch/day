# 前のコマから変わったコマだけを並べた1枚にする（bar：下だけ切りとる）
import sys,glob
from PIL import Image,ImageChops,ImageStat
src,out,mode=sys.argv[1:4]
last=None;keep=[]
for f in sorted(glob.glob(src+'/f*.jpg')):
    im=Image.open(f).convert('RGB'); W,H=im.size
    im=im.crop((0,int(H*.86),W,int(H*.975))) if mode=='bar' else im.crop((0,0,W,int(H*.24))) if mode=='top' else im
    if last is None or im.size!=last.size or ImageStat.Stat(ImageChops.difference(im,last)).mean[0]>(0.1 if mode=='top' else 0.35 if mode=='bar' else 0.12): keep.append(im); last=im
keep=keep[-60:]
m=90 if mode=='top' else 36 if mode=='bar' else 36; step=max(1,len(keep)/m); pick=[keep[int(i*step)] for i in range(min(m,len(keep)))]
print('kept',len(keep),'shown',len(pick))
if mode=='top': cols,w=6,280
elif mode=='bar': cols,w=3,560
else: cols,w=6,280
h=int(pick[0].height*w/pick[0].width); o=Image.new('RGB',(cols*(w+6),-(-len(pick)//cols)*(h+6)),'magenta')
for i,k in enumerate(pick): o.paste(k.resize((w,h)),(i%cols*(w+6),i//cols*(h+6)))
o.save(out,quality=72)
