// SPDX-License-Identifier: GPL-3.0-or-later
package dev.idroid.panel;
public final class DuoViewportTest {
    static void eq(float a,float b) { if (Math.abs(a-b)>0.0002f) throw new AssertionError(a+" != "+b); }
    public static void main(String[] args) {
        int[][] windows={{2448,1848},{1848,2448},{1248,1972},{1972,1248}};
        for(int[] w: windows) for(int q=0;q<4;q++) for(int mode=0;mode<3;mode++) {
            float a=w[0]==2448||w[1]==2448?2007f/2853f:1398f/2034f;
            if((q&1)!=0)a=1/a;
            float[] z=DuoViewport.size(w[0],w[1],a,mode);
            float left=(w[0]-z[0])/2, top=(w[1]-z[1])/2;
            if(mode==1){eq(z[0],w[0]);eq(z[1],w[1]);}
            else {eq(z[0]/z[1],a);
                if(mode==0 && (z[0]>w[0]+0.01f||z[1]>w[1]+0.01f))throw new AssertionError("fit");
                if(mode==2 && (z[0]<w[0]-0.01f||z[1]<w[1]-0.01f))throw new AssertionError("crop");
            }
            for(float u:new float[]{0f,.2f,.5f,.9f,1f}) for(float v:new float[]{0f,.3f,.5f,.8f,1f}) {
                float u2=DuoViewport.normalize(left+u*z[0],left,z[0]), v2=DuoViewport.normalize(top+v*z[1],top,z[1]);
                float x=DuoViewport.portraitX(u2,v2,q),y=DuoViewport.portraitY(u2,v2,q);
                float ru=q==0?x:q==1?y:q==2?1-x:1-y;
                float rv=q==0?y:q==1?1-x:q==2?1-y:x;
                eq(ru,u);eq(rv,v);
            }
        }
        eq(DuoViewport.normalize(-100,0,100),0);eq(DuoViewport.normalize(110,0,100),1);
        System.out.println("DuoViewportTest passed: all modes, four rotations, both Fold8 panels.");
    }
}
