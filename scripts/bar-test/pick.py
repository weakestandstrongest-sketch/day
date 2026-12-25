# 画面が変わったコマだけを残す（最大 22 枚）
import glob,hashlib,os,shutil
last=None; keep=[]
for f in sorted(glob.glob('/tmp/mu/r*.jpg')):
    h=hashlib.md5(open(f,'rb').read()).hexdigest()
    if h!=last: keep.append(f)
    last=h
print('changed frames',len(keep))
keep=keep[-60:]
step=max(1,len(keep)/22)
i=0.0;n=0
while int(i)<len(keep): shutil.copy(keep[int(i)],'/tmp/mu/k%02d.jpg'%n); n+=1; i+=step
