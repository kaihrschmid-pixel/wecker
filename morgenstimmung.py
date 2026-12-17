# Vereinfachte eigene Synthese des Hauptthemas (Edvard Grieg, 1875, gemeinfrei)
import numpy as np, wave
SR = 44100; E8 = 0.52
P = [(7,1),(4,1),(2,1),(0,1),(2,1),(4,1), (7,1),(4,1),(2,1),(0,1),(2,.5),(4,.5),(2,.5),(4,.5),
     (7,1),(4,1),(7,1),(9,1),(4,1),(9,1), (7,1),(4,1),(2,1),(0,3)]
CH = [(-12,-5,0,4),(-12,-5,0,4),(-15,-8,-3,4),(-12,-5,0,4)]
FL = [1,.35,.08,.03]; OB = [.6,.7,.5,.3,.18,.1]; ST = [1,.5,.33,.22,.14,.08]
# Grundton (MIDI), Melodieklang, Lautstärke, mit Streichern?
PH = [(76,FL,.30,0),(80,OB,.20,0),(71,FL,.36,0),(76,FL,.30,1)]
N = int((4*24*E8+4)*SR); out = np.zeros((N,2))
def note(m,t,d,h,a,att,rel,pan=.5,vib=.004):
    n=int((d+rel)*SR); x=np.arange(n)/SR; f=440*2**((m-69)/12)
    ph=2*np.pi*f*x - vib*f/5*np.cos(2*np.pi*5*x)*np.minimum(x/.4,1)
    s=sum(k*np.sin((i+1)*ph) for i,k in enumerate(h))/sum(h)
    s*=np.minimum(x/att,1)*np.where(x<d,1,np.cos(np.clip((x-d)/rel,0,1)*np.pi/2)**2)*a
    i=int(t*SR); e=min(N,i+n); out[i:e,0]+=s[:e-i]*(1-pan); out[i:e,1]+=s[:e-i]*pan
t=0
for root,h,a,full in PH:
    u=t
    for s,l in P:
        note(root+s,u,l*E8,h,a,.06,.32,.42)
        if full: note(root+s-12,u,l*E8,ST,.22,.09,.3,.6)
        u+=l*E8
    base=root if root<74 else root-12
    for b,c in enumerate(CH):
        for k in c: note(base+k,t+b*6*E8,6*E8,ST[:4],.10 if full else .055,.5,.7,.5,.002)
    t=u
wet=out.copy()
for d,g in ((.031,.25),(.067,.2),(.113,.16),(.181,.12),(.293,.08)):
    k=int(d*SR); wet[k:]+=out[:-k,::-1]*g
wet*=.9/np.abs(wet).max()
with wave.open('morgenstimmung.wav','wb') as w:
    w.setnchannels(2); w.setsampwidth(2); w.setframerate(SR); w.writeframes((wet*32767).astype('<i2').tobytes())
# Kontrolle: Grundfrequenz der ersten 6 Melodietöne
for i,(s,_) in enumerate(P[:6]):
    q=wet[int((i*E8+.08)*SR):int((i*E8+.34)*SR)].sum(1); F=np.abs(np.fft.rfft(q*np.hanning(len(q)),1<<17)); fr=np.fft.rfftfreq(1<<17,1/SR); F[fr<550]=0
    print(round(fr[F.argmax()],1),'soll',round(440*2**((76+s-69)/12),1))
print('Dauer',N/SR,'RMS',np.sqrt((wet**2).mean()))
