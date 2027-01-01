#include "hibilm.h"
#include <stdio.h>
int main(int c,char**v){HibiLM*m=hlm_open(v[1]);char l[4096];unsigned cp;while(1){int n=0;float p,s=0;int any=0;while(scanf("%x",&cp)==1&&cp){any=1;n=hlm_step(m,n,cp,&p);if(n<0)break;s+=p;printf("%.2f ",p);}if(!any)break;printf("= %.3f\n",s);}return 0;}
