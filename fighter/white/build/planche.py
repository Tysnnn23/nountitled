"""Final sheet from the cel renders:  python planche.py <dossier des rendus> <planche.jpg>"""
import sys
from PIL import Image, ImageDraw, ImageFont
R=sys.argv[1]+"/"; out=sys.argv[2]
f=lambda s:ImageFont.truetype('/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf',s)
def im(n):
    a=Image.open(R+n+'.png').convert('RGBA'); b=Image.new('RGBA',a.size,'white'); b.alpha_composite(a); return b.convert('RGB')
W=Image.new('RGB',(4480,3560),'white'); d=ImageDraw.Draw(W)
for i,(n,t) in enumerate((('front','Face'),('side','Profil'),('back','Dos'),('q34','Trois-quarts'))):
    a=im(n); a=a.resize((1120,1280),3); W.paste(a,(i*1120,70)); d.text((i*1120+560,40),t,fill='#2a2030',font=f(40),anchor='mm')
def row(y,names,w):
    x=(4480-len(names)*w)//2
    for n,t in names:
        a=im(n).resize((w-24,w-24),3); W.paste(a,(x+12,y)); d.rectangle((x+12,y,x+w-12,y+w-24),outline='#cfcad8',width=2); d.text((x+w//2,y+w+2),t,fill='#2a2030',font=f(28),anchor='mm'); x+=w
row(1390,[('face','Visage de face'),('face_s','Visage de profil'),('hair_back','Cheveux, dos'),('d_chest','Torse et cicatrice'),('d_button','Boutons'),('d_fur','Revers de fourrure'),('d_sash','Écharpe')],640)
row(2080,[('d_hat','Chapeau'),('d_fist','Poing'),('d_hand','Main détendue'),('d_foot','Sandale'),('d_vapor','Vapeur'),('d_curl','Boucles')],640) 
row(2780,[('x_grin','Grand sourire'),('x_laugh','Rire'),('x_focus','Concentré'),('x_surprise','Surprise'),('x_laugh_closed','Rire yeux fermés'),('x_smirk','Malice')],740)
W.save(out,quality=92)
