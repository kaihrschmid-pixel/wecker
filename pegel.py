# Aufruf: pegel.py ein.wav aus.wav (16 Bit) - gleicht leise Passagen sanft an, Limiter
import sys,wave,numpy as np
w=wave.open(sys.argv[1]);sr,c=w.getframerate(),w.getnchannels()
a=np.frombuffer(w.readframes(w.getnframes()),'<i2').reshape(-1,c)/32768
def db(x): return 20*np.log10(np.sqrt((x**2).mean())+1e-9)
h=sr//2; n=len(a)//h+1
lv=np.array([np.sqrt((a[max(0,(i-2)*h):(i+3)*h]**2).mean()+1e-12) for i in range(n)])
g=np.minimum(.13/lv,20)**.85            # Ziel ca. -18 dB, max. ~22 dB Anhebung
g=np.convolve(np.pad(g,2,'edge'),np.ones(5)/5,'valid')
x=a*np.interp(np.arange(len(a)),(np.arange(n)+.5)*h,g)[:,None]
# Limiter: 5-ms-Blockspitzen, Vorlauf und weiche Rückkehr
b=sr//200; m=len(x)//b+1
pk=np.array([np.abs(x[i*b:(i+1)*b]).max(initial=0) for i in range(m)])
r=np.minimum(1,.9/np.maximum(pk,1e-9)); k=20
r=np.array([r[max(0,i-k):i+k+1].min() for i in range(m)])
r=np.convolve(np.pad(r,k//2,'edge'),np.ones(k+1)/(k+1),'valid')
x*=np.interp(np.arange(len(x)),(np.arange(m)+.5)*b,r)[:,None]
o=wave.open(sys.argv[2],'wb');o.setnchannels(c);o.setsampwidth(2);o.setframerate(sr)
o.writeframes((np.clip(x,-.98,.98)*32767).astype('<i2').tobytes())
for t in (0,5,10,30,60,90,120,180,240): print(t,round(db(a[t*sr:(t+5)*sr]),1),'->',round(db(x[t*sr:(t+5)*sr]),1))
print('Spitze',np.abs(x).max())
