import json,struct,sys
f=open(sys.argv[1],'rb');n=struct.unpack('<Q',f.read(8))[0];h=json.loads(f.read(n))
for k,v in sorted(h.items()): print('TENSOR',k,v if k=='__metadata__' else (v['dtype'],v['shape']))
