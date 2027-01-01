# mitsume-v1-nano の言語モデル部分（重みの形から組んだもの）
import json,math,sys,torch,torch.nn.functional as F
from safetensors.torch import load_file
torch.set_num_threads(4)
class LM:
    def __init__(s,d,off=5,theta=1e4,half=False,scale=1.,eps=1e-6):
        w={k[10:]:v.float() for k,v in load_file(d+'/model.safetensors').items() if k.startswith('lm.shared.')};s.w=w;s.voc={c:i+off for i,c in enumerate(json.load(open(d+'/vocab.json')))};s.set(theta,half,scale,eps)
        s.E=torch.cat([w['emb_head.weight'],w['emb_tail.weight']@w['emb_tail_proj.weight'].T])
        c=json.load(open(d+'/config.json'))['lm']['shared'];s.am,s.fm=c['attn_map'],c['ffn_map']
    def set(s,theta,half,scale,eps=1e-6): s.theta,s.half,s.scale,s.eps=theta,half,scale,eps
    def nrm(s,x,k): return x*torch.rsqrt(x.pow(2).mean(-1,keepdim=True)+s.eps)*s.w[k]
    def rope(s,x):
        T,D=x.shape[-2],x.shape[-1];f=s.theta**(-torch.arange(0,D,2).float()/D);a=torch.arange(T).float()[:,None]*f;c,n=a.cos(),a.sin()
        if s.half: u,v=x[...,:D//2],x[...,D//2:];return torch.cat([u*c-v*n,u*n+v*c],-1)
        u,v=x[...,::2],x[...,1::2];return torch.stack([u*c-v*n,u*n+v*c],-1).flatten(-2)
    def __call__(s,ids):
        x=s.E[ids]*s.scale;B,T,_=x.shape
        for i in range(6):
            a,f=s.am[i],s.fm[i];h=s.nrm(x,f'layers.{i}.ln1.weight');q,k,v=F.linear(h,s.w[f'attns.{a}.qkv.weight']).split([512,128,128],-1)
            q=q.view(B,T,8,64).transpose(1,2);k=k.view(B,T,2,64).transpose(1,2);v=v.view(B,T,2,64).transpose(1,2);q,k=s.rope(q),s.rope(k)
            k,v=k.repeat_interleave(4,1),v.repeat_interleave(4,1)
            x=x+F.linear(F.scaled_dot_product_attention(q,k,v,is_causal=True).transpose(1,2).reshape(B,T,512),s.w[f'attns.{a}.proj.weight'])
            h=s.nrm(x,f'layers.{i}.ln2.weight');x=x+F.linear(F.silu(F.linear(h,s.w[f'ffns.{f}.fc_gate.weight']))*F.linear(h,s.w[f'ffns.{f}.fc_up.weight']),s.w[f'ffns.{f}.fc_down.weight'])
        return s.nrm(x,'norm.weight')@s.E.T
