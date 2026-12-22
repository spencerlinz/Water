#include <math.h>
#include <stdlib.h>
#include <string.h>
#include <dispatch/dispatch.h>
typedef struct {float x,y,z;} V;
static V sub(V a,V b){return (V){a.x-b.x,a.y-b.y,a.z-b.z};}
static float dot(V a,V b){return a.x*b.x+a.y*b.y+a.z*b.z;}
static V cross(V a,V b){return (V){a.y*b.z-a.z*b.y,a.z*b.x-a.x*b.z,a.x*b.y-a.y*b.x};}
static V mad(V a,V b,float t){return (V){a.x+b.x*t,a.y+b.y*t,a.z+b.z*t};}
static V closest(V p,V a,V b,V c){
 V ab=sub(b,a),ac=sub(c,a),ap=sub(p,a);float d1=dot(ab,ap),d2=dot(ac,ap);if(d1<=0&&d2<=0)return a;
 V bp=sub(p,b);float d3=dot(ab,bp),d4=dot(ac,bp);if(d3>=0&&d4<=d3)return b;
 float vc=d1*d4-d3*d2;if(vc<=0&&d1>=0&&d3<=0)return mad(a,ab,d1/(d1-d3));
 V cp=sub(p,c);float d5=dot(ab,cp),d6=dot(ac,cp);if(d6>=0&&d5<=d6)return c;
 float vb=d5*d2-d1*d6;if(vb<=0&&d2>=0&&d6<=0)return mad(a,ac,d2/(d2-d6));
 float va=d3*d6-d5*d4;if(va<=0&&(d4-d3)>=0&&(d5-d6)>=0)return mad(b,sub(c,b),(d4-d3)/((d4-d3)+(d5-d6)));
 float k=1/(va+vb+vc);return mad(mad(a,ab,vb*k),ac,vc*k);}
// For Tools/fit_hands.py: the distance (unsigned) from each point to the nearest triangle (9 floats each)
void distance(const float*pts,int np,const float*tris,int nt,float*dist){
 const V*P=(const V*)pts;const V*T=(const V*)tris;
 dispatch_apply(np,dispatch_get_global_queue(QOS_CLASS_UTILITY,0),^(size_t i){
  V p=P[i];float best=1e9;
  for(int t=0;t<nt;t++){V a=T[3*t],b=T[3*t+1],c=T[3*t+2];
   float lx=fminf(a.x,fminf(b.x,c.x)),hx=fmaxf(a.x,fmaxf(b.x,c.x)),ly=fminf(a.y,fminf(b.y,c.y)),hy=fmaxf(a.y,fmaxf(b.y,c.y)),lz=fminf(a.z,fminf(b.z,c.z)),hz=fmaxf(a.z,fmaxf(b.z,c.z));
   float ex=fmaxf(0,fmaxf(lx-p.x,p.x-hx)),ey=fmaxf(0,fmaxf(ly-p.y,p.y-hy)),ez=fmaxf(0,fmaxf(lz-p.z,p.z-hz));
   if(ex*ex+ey*ey+ez*ez>=best)continue;
   V q=sub(p,closest(p,a,b,c));float d=dot(q,q);if(d<best)best=d;}
  dist[i]=sqrtf(best);});}
// The generalized winding number at each point: about 1 inside, 0 outside, whatever holes and overlaps the model has
void winding(const float*pts,int np,const float*tris,int nt,float*wind){
 const V*P=(const V*)pts;const V*T=(const V*)tris;
 dispatch_apply(np,dispatch_get_global_queue(QOS_CLASS_UTILITY,0),^(size_t i){V p=P[i];float w=0;
  for(int t=0;t<nt;t++){V A=sub(T[3*t],p),B=sub(T[3*t+1],p),C=sub(T[3*t+2],p);float la=sqrtf(dot(A,A)),lb=sqrtf(dot(B,B)),lc=sqrtf(dot(C,C));
   w+=2*atan2f(dot(A,cross(B,C)),la*lb*lc+dot(A,B)*lc+dot(B,C)*la+dot(C,A)*lb);}
  wind[i]=w/(4*M_PI);});}
// orthographic raster: verts already in view (x right,y up,z toward viewer), px units; colour per tri; writes rgb,z
void raster(const float*v,int nt,const float*col,int W,int H,float*rgb,float*zb){
 for(int t=0;t<nt;t++){const V*T=(const V*)v+3*t;V n=cross(sub(T[1],T[0]),sub(T[2],T[0]));float l=sqrtf(dot(n,n));if(l<1e-9)continue;
  float nz=fabsf(n.z/l),sh=0.25f+0.55f*nz+0.2f*fabsf((n.x*-0.5f+n.y*0.7f+n.z*0.5f)/l);
  float area=(T[1].x-T[0].x)*(T[2].y-T[0].y)-(T[1].y-T[0].y)*(T[2].x-T[0].x);if(fabsf(area)<1e-9)continue;
  int x0=fmaxf(0,floorf(fminf(T[0].x,fminf(T[1].x,T[2].x)))),x1=fminf(W-1,ceilf(fmaxf(T[0].x,fmaxf(T[1].x,T[2].x))));
  int y0=fmaxf(0,floorf(fminf(T[0].y,fminf(T[1].y,T[2].y)))),y1=fminf(H-1,ceilf(fmaxf(T[0].y,fmaxf(T[1].y,T[2].y))));
  for(int y=y0;y<=y1;y++)for(int x=x0;x<=x1;x++){float px=x+.5f,py=y+.5f;
   float a=((T[1].x-px)*(T[2].y-py)-(T[1].y-py)*(T[2].x-px))/area,b=((T[2].x-px)*(T[0].y-py)-(T[2].y-py)*(T[0].x-px))/area,c=1-a-b;
   if(a<0||b<0||c<0)continue;float z=a*T[0].z+b*T[1].z+c*T[2].z;int i=(H-1-y)*W+x;if(z<=zb[i])continue;zb[i]=z;
   rgb[3*i]=col[3*t]*sh;rgb[3*i+1]=col[3*t+1]*sh;rgb[3*i+2]=col[3*t+2]*sh;}}}
