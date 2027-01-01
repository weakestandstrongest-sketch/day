import struct,array,random,os
o=open('r.hlm','wb')
def put(b): o.write(b); o.write(b'\0'*(-len(b)%64))
n=7454; put(struct.pack('<4sI',b'HLM1',n)); put(struct.pack(f'<{n}I',*range(0x3000,0x3000+n))); put(struct.pack(f'<{n}H',*range(5,5+n)))
def mat(r,c): put(array.array('f',[0.0004]*r).tobytes()); put(bytes((x%255 if x%255!=128 else 1) for x in os.urandom(r*c)))
mat(3072,512);mat(4387,64);mat(64,512)
for i in range(2): mat(768,512);mat(512,512)
one=array.array('f',[1.0]*512).tobytes()
for i in range(6):
    f=576 if i==2 else 640; mat(f,512);mat(f,512);mat(512,f);put(one);put(one)
put(one)
