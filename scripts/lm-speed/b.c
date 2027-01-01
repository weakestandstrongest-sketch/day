#include "hibilm.h"
#include <stdio.h>
#include <stdlib.h>
#include <time.h>
static double now(){struct timespec t;clock_gettime(CLOCK_MONOTONIC,&t);return t.tv_sec*1e3+t.tv_nsec/1e6;}
int main(int c,char**v){HibiLM*m=hlm_open("r.hlm");if(!m)return puts("bad"),1;float p;double t=now();int n=0;
for(int i=0;i<80;i++){n=hlm_step(m,n,0x3000+(i*37)%5000,&p);}double a=now();printf("80字 %f ms/字 lp %f\n",(a-t)/80,p);
t=now();for(int i=0;i<2000;i++)hlm_step(m,n,0x3000+i+1,&p);printf("子 %f us\n",(now()-t)/2);return 0;}
