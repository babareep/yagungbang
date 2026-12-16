"""Blender background build. Measurements and control sections in cm, +Z faces camera."""
from pathlib import Path
import runpy
from math import pi, sin, cos, sqrt, exp, radians, atan2
import sys
import bpy
import bmesh
from mathutils import Vector as V

HERE = Path(__file__).resolve().parent
GAME = HERE.parents[1]
REVIEW = GAME.parent / 'clay-review'
DEST = GAME / 'assets/models/athlete'
for folder in (REVIEW, DEST):
    folder.mkdir(exist_ok=True, parents=True)

bpy.ops.wm.read_factory_settings(use_empty=True)
C = bpy.context
scene = C.scene
scene.render.engine = 'CYCLES'
scene.cycles.samples = 5
scene.cycles.use_denoising = True
scene.render.resolution_percentage = 100
scene.view_settings.view_transform = 'AgX'
bpy.context.preferences.filepaths.save_version = 0
WHITE, NAVY, GOLD = 'f4f6fa','163154','daa55d'
SKIN, EAR, HAIR, SHADOW = 'cf8965','b77054','231c1b','945039'
SHOE, GREY, BLACK = '172435','bacee1','151820'
LEATHER, SEAM = 'aa5427','542c1f'
SIDES = [(1,'L'),(-1,'R')]

def xyz(p):
    return V((p[0], -p[2], p[1])) * .01

def linear(col):
    return tuple((int(col[i:i+2],16)/255)**2.2 for i in (0,2,4))+(1.,)

def mat(name, color):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    bs = m.node_tree.nodes.get('Principled BSDF')
    bs.inputs['Roughness'].default_value = .67
    bs.inputs['Base Color'].default_value = linear(color)
    node = m.node_tree.nodes.new('ShaderNodeVertexColor')
    node.layer_name = 'Color'
    m.node_tree.links.new(node.outputs[0],bs.inputs['Base Color'])
    return m

materials = [mat('Surface', WHITE),mat('Club',NAVY),mat('Trim',GOLD),mat('Cotton',WHITE)]
bones={}
def bone(name, parent, p, end):
    bones[name]=(parent,p,end)

spine = [('Root',0),('Pelvis',96),('Spine1',105),('Spine2',115),
         ('Spine3',125),('Chest',136),('Neck',151),('Head',158)]
for i,(name,y) in enumerate(spine):
    bone(name, spine[i-1][0] if i else None,(0,y,0),(0,spine[i+1][1] if i<7 else 181,0))

for s,side in SIDES:
    for names, points, parent in [
        (['Clavicle','UpperArm','Forearm','Hand'],[(4,145,0),(20.5,147,0),(32.5,116,0),(39,90,5),(41,81,7)],'Chest'),
        (['Thigh','Shin','Foot','Toe'],[(10,96,0),(12,53,2),(13,10,0),(13,4,15),(13,4,21)],'Pelvis')]:
        for name,a,b in zip(names,points,points[1:]):
            bone(name+side,parent,(s*a[0],*a[1:]),(s*b[0],*b[1:]))
            parent=name+side

def mix(a,b,f):
    f=max(0,min(1,f))
    return {a:1-f,b:f}

def trunk(y):
    for k,(a,h) in enumerate(spine[1:6],1):
        if y<=h+5:
            return mix(spine[max(1,k-1)][0],a,(y-h+5)/10) if k>1 else 'Pelvis'
    return 'Chest'

parts = {}
def part(name):
    global v,f,weights,colors,indices,section
    section=name
    v,f,weights,colors,indices=parts.setdefault(name,([],[],[],[],[]))

# All continuous sections share vertices across rings. Color/weights are authored per point.
def bands(rows,col,w,closed=True,caps=True):
    if section in ('Jersey','Trousers') and (col!=WHITE or len(rows)<6):
        part('Stitch'+section)
        origin=section[6:]
        bands(rows,col,w,closed,caps)
        part(origin)
        return
    n=len(rows[0])
    start=len(v)
    idx={NAVY:1,GOLD:2,WHITE:3}.get(col,0)
    for j,row in enumerate(rows):
        for i,p in enumerate(row):
            v.append(xyz(p))
            weights.append(w(j,i,p) if callable(w) else w)
            colors.append(linear(col(j,i,p) if callable(col) else col))
            if j and (closed or i+1<n):
                a=start+j*n+i
                b=start+j*n+(i+1)%n
                f.append((a-n,b-n,b,a))
                indices.append(idx)
    if caps:
        f.extend([tuple(range(start+n-1,start-1,-1)),tuple(range(len(v)-n,len(v)))])
        indices.extend([idx,idx])

def loft(data,col,w,n=20,warp=None):
    rows=[]
    for j,(y,x,z,rx,rz) in enumerate(data):
        row=[]
        for i in range(n):
            t=i*2*pi/n
            p=V((x+sin(t)*rx,y,z+cos(t)*rz))
            if warp:
                p=warp(p,t,j)
            row.append(p)
        rows.append(row)
    bands(rows,col,w)

def oval(p,r,col,w,n=12,m=7):
    loft([(p[1]+r[1]*sin(a),p[0],p[2],r[0]*cos(a),r[2]*cos(a))
          for a in [(i/m-.5)*3.06 for i in range(m+1)]],col,w,n)

def cord(points,r,col,w,n=6):
    rows=[]
    u=None
    for j,pt in enumerate(points):
        tangent=(V(points[min(j+1,len(points)-1)])-V(points[max(0,j-1)])).normalized()
        if u is None:
            u=tangent.orthogonal()
        b=tangent.cross(u).normalized()
        u=b.cross(tangent).normalized()
        radius=r[j] if isinstance(r,list) else r
        rows.append([V(pt)+radius*(u*cos(i*2*pi/n)+b*sin(i*2*pi/n)) for i in range(n)])
    bands(rows,col,w)

def wrinkles(p,t,j):
    a=.33*sin(6*t+.72*j)+.17*sin(10*t-.55*j)
    return p+V((sin(t)*a,.44*sin(3*t+.67*j),cos(t)*a))

def body():
    part('Jersey')
    data=[(103,16.1,11),(105,16.2,11.2),(106,17.6,12.1),(107.4,18.2,12.4),
          (108,17.4,12),(109,17.8,12.4),(110.5,17,11.7),(112,17.5,12.2),
          (114,17.1,12.1),(118,16.7,12.4),(123,17.6,12.6),(127,18.7,12.9),
          (131,19.3,13),(135,20.6,13.4),(139,21.6,13.2),(143,22.5,12.3),
          (146,22.4,11.6),(148,21,10.2),(150,17,8.8),(152,10.4,7.9),(153,7.6,7.2)]
    def shirt(p,t,j):
        if j<10:
            p=wrinkles(p,t,j)
        else:
            p.z+=.8*sin(t*2)**2*max(0,cos(t))*exp(-((p.y-138)/6)**2)
        return p
    wt=lambda j,i,p:trunk(p.y)
    loft([(y,0,0,x,z) for y,x,z in data],WHITE,wt,60,shirt)
    for s,side in SIDES:
        path=[]
        for j,(y,rx,rz) in enumerate(data):
            x=s*(1.55+max(0,y-138)*.39)
            path.append(shirt(V((x,y,rz*sqrt(1-(x/rx)**2)+.13)),atan2(x,rx),j))
        cord(path,.22,NAVY,wt)
    for y,z in [(111,12.35),(118,12.6),(125,12.95),(132,13.35),(139,13.45)]:
        oval((0,y,z),(.56,.56,.3),GREY,trunk(y),9,4)
    part('Inner')
    loft([(149.8,0,0,9,8.9),(152,0,0,8.5,8.3),(153.5,0,0,7.5,7.5)],NAVY,'Chest',28)
    part('Skin')
    loft([(148,0,0,8,7),(152,0,0,7.1,6.65),(155,0,0,6.3,6.4),
          (158,0,.3,6.2,6.5),(162,0,.6,6.6,7.1),(166,0,1,6,7)],SKIN,
          lambda j,i,p:mix('Neck','Head',(p.y-155)/7) if j>1 else mix('Chest','Neck',j*.6),28)
    part('Trousers')
    loft([(88,0,-1.4,8,8.4),(91,0,-1.1,15,10.1),(94,0,-1.25,17.6,11.8),
          (99,0,-.7,18.2,12.7),(103,0,0,17.6,11.8),(105,0,0,16.5,11.5)],WHITE,'Pelvis',32)
    part('Belt')
    loft([(100,0,-.25,18.25,12.7),(100.5,0,-.25,18.45,12.9),
          (104.6,0,0,17.45,12.25),(105,0,0,17.2,12.1)],SHOE,'Pelvis',40)
    for i in range(8):
        t=(i+.5)*pi/4
        cord([(sin(t)*a,y,cos(t)*b) for a,y,b in [(18.4,99.4,12.9),(18.65,101,13.05),
             (17.6,104.6,12.45),(17,105.5,12.2)]],.68,WHITE,'Pelvis')
    cord([(-3,100.8,12.8),(-3,104.2,12.6),(3,104.2,12.6),(3,100.8,12.8),(-3,100.8,12.8)],.38,GREY,'Pelvis')
    cord([(0,102.5,12.8),(3.3,102.5,12.9)],.28,GREY,'Pelvis')

def leg(s,k):
    th,sh,ft,to=[a+k for a in ('Thigh','Shin','Foot','Toe')]
    part('Trousers')
    def wt(j,i,p):
        if p.y>83:
            return mix(th,'Pelvis',(p.y-83)/16)
        return mix(sh,th,(p.y-47)/12)
    sections=[(12,13,0,5.8,6),(13,13,0,6.5,6.7),(14,13,0,6.3,6.1),(15,13,0,6.6,6.5),
        (17,13,0,6.3,6.5),(20,13,0,6.6,6.6),(26,13,-.5,6.7,7.2),(34,12.8,-1,7.6,8.2),
        (41,12.6,0,7.7,8.1),(47,12.3,1,7.4,7.8),(49,12.1,1.6,7.9,7.9),(51,12,1.8,7.4,7.8),
        (53,12,2,7.6,8.1),(55,12,2,7.7,8.2),(57,12,1.7,7.6,8.15),(59,12,1.4,8.1,8.8),
        (62,11.8,1,8.1,9.2),(69,11,.7,8.8,10),(76,10.6,0,9.55,11.2),
        (83,10,-.4,10,11.8),(88,9.25,-.8,10.15,12.1),(93,8.95,-1,10,12),(97,9,-1,8.7,11.8)]
    loft([(y,s*x,z,a,b) for y,x,z,a,b in sections],WHITE,wt,40,wrinkles)
    cord([(s*(x+a+.29),y,z) for y,x,z,a,b in sections[1:]],.29,NAVY,wt)
    part('Socks')
    loft([(8,13*s,0,4.9,5),(12,13*s,0,5,5.1),(16,13*s,0,5.6,6)],NAVY,sh,16)
    part('Cleats')
    def boot(j,i,p):
        return mix(ft,to,(p.z-13)/5)
    for layer,col in [([(1,5.6,14),(1.7,6.1,14.4),(3.1,6.2,14.6)],SHOE),
                      ([(2.2,6.3,14.5),(3.8,6.2,14.5),(5,6,14.2),(6,5.9,13.8),
                       (7.1,5.7,12),(8.5,5.5,10.7),(10,5.4,8.7),(11.6,5.3,6.7)],WHITE)]:
        loft([(y,13*s,rz-7,rx,rz) for y,rx,rz in layer],col,boot,22,
             lambda p,t,j:p+V((s*.5*cos(t)+.65*sin(t)*sin(t*2),0,0)))
    for z in (-3,1,13,18):
        for a in (-1,1):
            cord([(s*13+3*a,0,z),(s*13+3*a,1.7,z)],.8,SHOE,ft if z<15 else to)
    for a in (-1,1):
        cord([(13*s+5.2*a,7,-2),(13*s+5.9*a,4.8,6),(13*s+5.7*a,6.2,11),
              (13*s+4.8*a,5.8,16)],[.55,1.1,.68,.13],NAVY,ft)
    for i in range(5):
        z=6+i*1.69
        y=11.5-i*.94
        cord([(13*s-2.9,y-.5,z),(13*s,y+.49,z+.4),(13*s+2.9,y-.5,z+.75)],.27,GREY,ft)
    part('LegGuard'+k)
    loft([(10,s*13,4,5.8,4.5),(17,s*13,5,7.1,5),(41,s*12,5.4,8.4,5.6),
          (48,s*12,6,8.3,5),(51,s*12,5,7.4,4.6)],NAVY,sh,16)
    for y,x in [(21,13),(39,12.5)]:
        loft([(y,s*x,0,8,9),(y+2,s*x,0,8,9)],SHOE,sh,16)
    oval((12*s,53,9),(8.5,8,4.5),NAVY,sh)

def arm(s,k):
    up,low,hand=[a+k for a in ('UpperArm','Forearm','Hand')]
    def wt(j,i,p):
        if p.y>138:
            return mix(up,'Clavicle'+k, max(0,(p.y-139)/14)*max(0,min(1,(26-s*p.x)/10)))
        if p.y<94:
            return mix(hand,low,(p.y-87)/7)
        return mix(low,up,(p.y-110)/12)
    part('Inner')
    loft([(y,s*x,z,a,b) for y,x,z,a,b in [
        (88,39.6,5.6,3.6,3.8),(90,39,5,3.6,3.8),(92,38.6,4.8,3.8,3.9),
        (99,37,3.5,4.25,4.6),(105,35.5,2,5.2,5.5),(110,34.5,1,5.45,5.5),
        (113,33.6,.4,5.1,5.1),(115,33,0,4.9,5.1),(117,32,0,5,5.1),
        (119,31.4,0,5.35,5.65),(122,30,0,5.8,6),(128,28,0,6.1,6.4),
        (134,26,0,6.6,6.65),(138,24,0,6.8,7)]],NAVY,wt,30,wrinkles)
    part('Jersey')
    def sleeve(p,t,j):
        p=wrinkles(p,t,j)
        p.y+=s*sin(t)*(2.2 if j<5 else -.65)-max(0,j-6)*.72
        return p
    loft([(y,s*x,0,a,b) for y,x,a,b in [(125,29,7.25,7.8),(126,28.8,7.45,7.88),(128,28,7.2,7.7),
          (131,27,7.75,8.5),(133,26,7.6,8.3),(137,25,8.1,8.9),(142,23,8.6,9.1),
          (146,21,8.9,9.2),(149,20,8.2,7.6),(151.5,18.7,6,5.2),(152.4,17,3.2,3.3)]],WHITE,wt,38,sleeve)
    for y,c in [(126,NAVY),(127.4,GOLD)]:
        loft([(h,s*(28.8-(h-126)*.36),0,8.04,8.41) for h in (y,y+.76)],c,up,22,
             lambda p,t,j:p+V((0,2.2*s*sin(t),0)))
    part('Elbow'+k)
    loft([(y,x*s,-1.3,a,a) for y,x,a in [(111,34,5.6),(114,33,6.2),(120,31,6.7),(123,30,6.5)]],SHOE,wt,16)
    for gear,c in [('Palm',SKIN),('BatGlove',GREY)]:
        part(gear+k)
        loft([(y,x*s,z,rx,rz) for y,x,z,rx,rz in [(79,41,7,2.3,3.8),(81,41,7,2.65,4.4),
            (85,40.4,6.4,2.25,4.45),(88,39.5,5.5,2.62,3.42),(91,38.9,5,2.85,3.4)]],c,hand,12)
        for i,base in enumerate(['Index','Middle','Ring','Little','Thumb']):
            z=10-i*2
            points=[(41*s,81,z),(41.1*s,77.5,z+.65),(39.5*s,75,z+1),(37.5*s,74+(i-1)**2*.5,z+1.2)]
            if i==4:
                points=[(40*s,86,8),(38*s,84,10),(37*s,81,11),(36*s,80,10)]
            bone(base+k,hand,points[0],points[-1])
            cord(points,[1.15,1.07,.98,.6],c,base+k,8)
        if gear=='BatGlove':
            cord([(39*s,90,5),(39.7*s,87,5.6)],3.94,NAVY,hand,12)
    part('Mitt'+k)
    # pocket, binding, folded finger stalls and cross laces
    loft([(y,s*x,z,a,b) for y,x,z,a,b in [(66,44,7.4,3,4),(68,43,7,4,9),(74,42,7,5.7,12),
        (82,41,6,6,11),(87,40,5,5,8),(90,39,5,4.7,6)]],LEATHER,hand,18)
    for i in range(5):
        z= -1+i*4
        path=[(45*s,85,z),(47*s,78,z),(47*s,71+abs(i-2),z+.5),(43*s,66+abs(i-2),z+1)]
        cord(path,[1.25,2.32,2.38,2],LEATHER,hand,10)
        cord([(x+s*1.6,y,h-1.8) for x,y,h in path],.36,SEAM,hand)
        cord([(47*s,70,z-2),(49.6*s,72,z),(48*s,74,z+2)],.56,SEAM,hand)
    cord([(40*s,87,10),(39*s,81,16),(38*s,74,18),(38*s,69,16)],[3.4,4.4,3.8,1.9],LEATHER,hand,10)
    cord([(39*s,89,5),(40*s,86,5)],5.8,SEAM,hand,12)

def head():
    part('Skin')
    h='Head'
    face=[(157.8,2,6,3.2),(158.35,3.6,5,5.54),(159.6,5.16,3.3,7.55),(160.6,6.4,2.8,8),
        (162,6.9,1.9,9.2),(163,7.15,1.45,9.65),(164.5,7.55,.8,10),(166,8,.3,10.4),
        (167.5,8.3,0,10.35),(168.6,8.43,0,10.3),(169.5,8.5,0,10.2),
        (170.4,8.5,0,10.23),(171.6,8.55,0,10.6),(173,8.58,0,10.6),
        (175.5,8.46,0,10.25),(178,7.87,0,9.71),(180.6,6.45,0,8.32),
        (182.4,4,0,5.75),(183,1,0,1.8)]
    def features(p,t,j):
        if cos(t)>0:
            x,y=abs(p.x),p.y
            a=lambda x0,y0,w,d:exp(-((x-x0)/w)**2-((y-y0)/d)**2)
            p.z+=1.04*a(4.95,166.6,2.95,2.1)-.42*a(3.35,169.65,1.9,1.1)
            p.z+=1.41*a(.05,167,1.15,3.76)+.62*a(3.45,171.3,2.2,.8)
            p.z+=.55*a(3.25,162.4,2.6,2.72)+.51*a(3.66,159.8,2.4,1.75)
        p.x*=1.075
        return p
    loft([(y,0,z,a,b) for y,a,z,b in face],SKIN,h,64,features)
    loft([(164.4,0,11.2,.5,.51),(165,0,11.65,1.5,1.17),(165.7,0,11.89,1.34,1.69),
          (166.35,0,11.64,1.17,1.55),(168.5,0,10.52,.98,1.42),(171.4,0,9.8,1.3,1.12)],SKIN,h)
    for s,k in SIDES:
        oval((1.22*s,165.25,11.37),(.93,.72,.96),SKIN,h)
        oval((1.18*s,164.9,12.02),(.48,.2,.25),'602e22',h,8,4)
        oval((s*8.66,166.85,-.54),(1.64,3.17,1.67),SKIN,h)
        oval((s*9.6,167,-.04),(.71,2.14,1.18),EAR,h)
        cord([(s*9.57,165.8,.38),(s*9.98,168,.24),(s*9.07,169,.34)],.24,SKIN,h)
        # Almond shaped cornea surface with raised lid rims.
        def pos(t,dy=0,dz=0):
            return V((s*(3.52+1.95*t),169.46+.18*t+dy,10.11-.94*t-.46*t*t+dz))
        rows=[]
        for j in range(7):
            row=[]
            for i in range(17):
                t=(i-8)/8
                row.append(pos(t,(j-2.55)*.212*(1-t*t),.19*sin(pi*j/6)))
            rows.append(row)
        bands(rows,'dfc9b9',h,False,False)
        for r,c in [(.71,'41291e'),(.28,'1b1316')]:
            p=pos(0,.04,.16)
            rings=[]
            for j in range(9):
                t=(j-4)*.246
                rings.append([pos(x*r/1.78*sqrt(1-t*t),t*r*.86+.055,.18+.12*(1-t*t)*(1-x*x)+(.06 if r<.5 else 0))
                              for x in [i/5 for i in range(-5,6)]])
            bands(rings,c,h,False,False)
        oval(pos(-.12,.22,.38),(.105,.10,.1),WHITE,h,6,4)
        cord(rows[0],.108,EAR,h)
        cord(rows[-1],.11,HAIR,h)
        cord([pos(t,.31+1.01*(1-t*t),-.13) for t in (-1,-.6,0,.6,1)],.08,EAR,h)
        cord([(s*x,y,z) for x,y,z in [(1.25,171.17,10.77),(2.4,171.52,10.65),(4.4,171.8,9.72),
              (5.18,171.78,9.04),(6.12,171.37,7.74)]],[.15,.44,.41,.29,.06],HAIR,h,8)
    lip=[(-2.9,162.32,10.7),(-1.45,162.25,11.16),(-.59,162.33,11.29),(0,162.2,11.33),
         (.59,162.33,11.29),(1.45,162.25,11.16),(2.9,162.32,10.7)]
    cord([(x,y+.12,z) for x,y,z in lip],[.06,.27,.33,.26,.33,.27,.06],'a55945',h)
    cord([(x,y-.25,z) for x,y,z in lip],[.04,.32,.38,.42,.38,.32,.04],'bd7058',h)
    cord([(x,y-.03,z+.35-.19*abs(x)/3) for x,y,z in lip],.085,'662d24',h)
    part('Hair')
    loft([(164,0,0,8.18,10.88),(166,0,0,8.48,11.09),(172,0,0,9.12,11.34),
          (176,0,0,8.96,10.96),(179,0,0,8.22,9.77),(182,0,0,5.52,6.72),
          (183.47,0,0,1.45,1.8)],HAIR,h,36,
         lambda p,t,j:p+V((0,(11.7*max(0,(cos(t)+.58)/1.58)**.82+sin(18*t)*.56)*max(0,1-j/3),0)))
    for s,k in SIDES:
        cord([(s*8.89,174,2),(s*8.74,170,3),(s*8.51,167.1,3.55)],[1.2,.92,.46],HAIR,h,9)
    for name,rx,ry in [('Cap',1,1),('Helmet',1.085,1.043)]:
        part(name)
        profile=[(172.9,9.22,11.29),(173.25,9.47,11.52),(174,9.5,11.55),(178,9.21,11.29),
                 (181.3,7.84,9.73),(183.35,5.23,6.6),(184.4,2.45,3),(184.62,1,1)]
        loft([(y,0,0,a*rx,b*ry) for y,a,b in profile],NAVY,h,36)
        for i in range(6):
            t=pi*(i+.5)/3
            cord([(sin(t)*a*rx,y,cos(t)*b*ry) for y,a,b in profile],.104,SHOE,h)
        oval((0,184.7,0),(.85,.47,.85),NAVY,h)
        bill=[]
        for i in range(25):
            t=(i-12)/12
            x=9.28*t
            y=173.81-1.62*t*t
            z=11.13*sqrt(1-.91*t*t)
            edge=9+9.65*sqrt(1-t*t)
            bill.append([(x,y+d-.087*(r-z),r) for r,d in ((z-1,0),(edge-.35,0),(edge,-.21),(edge,-.5),(z-1,-.59))])
        bands(bill,NAVY,h)
        if name=='Helmet':
            for s,k in SIDES:
                oval((9.52*s,168.75,1.3),(1.9,6.22,5.5),NAVY,h)
                oval((11.3*s,167,0),(.26,1.94,1.95),BLACK,h)
        cord([(-1.95,179.89,10.52),(0,177.55,11.37),(1.95,179.89,10.52)],.44,GOLD,h)
        cord([(0,177.55,11.37),(0,175.15,11.62)],.44,GOLD,h)

def armor():
    part('Protector')
    for i in range(6):
        y=111+i*6
        oval((0,y,11.95),(14+1.3*i,4.3,4),SHOE,trunk(y),16,5)
    for s,k in SIDES:
        cord([(s*8,109,15),(s*12,135,15.7),(s*11,147,10),(s*11,151,-1),(s*10,137,-12.2)],
             1.48,NAVY,lambda j,i,p:trunk(p.y),8)
    part('Mask')
    for y in (158,162,166,173):
        cord([(x,y,14.8-.065*x*x) for x in range(-12,13,2)],.45,SHOE,'Head',8)
    for x in (-9,-3,3,9):
        cord([(x,y,14.8-.065*x*x) for y in (158,173)],.43,SHOE,'Head',8)

body()
head()
armor()
for side in SIDES:
    leg(*side)
    arm(*side)

armature = bpy.data.armatures.new('Pro183')
rig = bpy.data.objects.new('Pitcher',armature)
C.collection.objects.link(rig)
C.view_layer.objects.active = rig
rig.select_set(True)
bpy.ops.object.mode_set(mode='EDIT')
for name,(parent,p,end) in bones.items():
    b=armature.edit_bones.new(name)
    b.head,b.tail=xyz(p),xyz(end)
    if parent:
        b.parent=armature.edit_bones[parent]
bpy.ops.object.mode_set(mode='OBJECT')
rig.show_in_front=True
armature.display_type='STICK'

def build(name,part):
    vertices,faces,groups,colors,indices=part
    mesh=bpy.data.meshes.new(name)
    mesh.from_pydata(vertices,[],faces)
    obj=bpy.data.objects.new(name,mesh)
    C.collection.objects.link(obj)
    for m in materials:
        mesh.materials.append(m)
    mesh.polygons.foreach_set('material_index',indices)
    bm=bmesh.new()
    bm.from_mesh(mesh)
    bmesh.ops.recalc_face_normals(bm,faces=bm.faces[:])
    bm.to_mesh(mesh)
    bm.free()
    mesh.shade_smooth()
    attr=mesh.color_attributes.new(name='Color',type='FLOAT_COLOR',domain='POINT')
    for i,(c,w) in enumerate(zip(colors,groups)):
        attr.data[i].color=c
        if isinstance(w,str):
            w={w:1}
        assert abs(sum(w.values())-1)<.00001 and all(key in bones for key in w)
        for key,val in w.items():
            if val>0:
                group=obj.vertex_groups.get(key) or obj.vertex_groups.new(name=key)
                group.add([i],val,'REPLACE')
    obj.parent=rig
    obj.modifiers.new('Deform','ARMATURE').object=rig
    return obj

objects=[build(name,part) for name,part in parts.items()]
finish=runpy.run_path(str(HERE/'clay.py'))['smooth_kit']
for ob in objects:
    if ob.name in ('Jersey','Trousers'):
        finish(ob)
for key in ('Jersey','Trousers'):
    bpy.ops.object.select_all(action='DESELECT')
    obj=bpy.data.objects[key]
    trim=bpy.data.objects['Stitch'+key]
    objects.remove(trim)
    obj.select_set(True)
    trim.select_set(True)
    C.view_layer.objects.active=obj
    bpy.ops.object.join()
in_game=['Skin','Hair','Jersey','Inner','Belt','Trousers','Socks','Cleats','PalmR','MittL','Cap']
def export():
    for level,ratio in enumerate([1,.52,.18]):
        batch=[]
        for obj in objects:
            if not level:
                batch.append(obj)
                continue
            lod=obj.copy()
            lod.data=obj.data.copy()
            lod.name=obj.name+'Detail'+str(level)
            C.collection.objects.link(lod)
            C.view_layer.objects.active=lod
            dec=lod.modifiers.new('Reduction','DECIMATE')
            lod.modifiers.move(1,0)
            dec.ratio=ratio
            bpy.ops.object.modifier_apply(modifier=dec.name)
            lod.data.validate()
            batch.append(lod)
        tris=sum(sum(len(poly.vertices)-2 for poly in o.data.polygons) for o,b in zip(batch,objects) if b.name in in_game)
        print('LOD',level,'pitcher',tris,flush=True)
    # Combine permanently co-visible pieces in the export only.
    for suffix in ('','Detail1','Detail2'):
        bpy.ops.object.select_all(action='DESELECT')
        for key in ('Skin','Hair','Jersey','Inner','Belt','Trousers','Socks','Cleats'):
            ob=bpy.data.objects[key+suffix]
            if not suffix:
                duplicate=ob.copy()
                duplicate.data=ob.data.copy()
                C.collection.objects.link(duplicate)
                ob=duplicate
            ob.select_set(True)
            C.view_layer.objects.active=ob
        bpy.ops.object.join()
        C.object.name='Uniform'+suffix
        # Sculpt girth locally around limbs, not the root or joints. Endpoints are fixed.
        obj=C.object
        obj.shape_key_add(name='Basis')
        for shape in ('Mass','Power'):
            key=obj.shape_key_add(name=shape)
            for vertex in key.data:
                x,z,y=vertex.co
                ax=abs(x)
                if y<.17 or y>1.526:
                    continue
                if ax>.218 and y>.85:
                    center=.205+(.147e1-y)*.336
                    g=exp(-((y-1.343)/.132)**2)+.75*exp(-((y-1.064)/.1)**2)
                    a=g*(.21 if shape=='Power' else .125)
                elif y<.96:
                    center=.10
                    a=(.135 if shape=='Power' else .16)*exp(-((y-.727)/.155)**2)
                elif shape=='Power':
                    center=0
                    a=.091*exp(-((y-1.373)/.116)**2)
                else:
                    center=0
                    a=.17*exp(-((y-1.089)/.266)**2)
                vertex.co.x+=(ax-center)*a*(1 if x>0 else -1)
                vertex.co.y+=z*a
    bpy.ops.object.select_all(action='SELECT')
    for ob in objects:
        if ob.name in ('Skin','Hair','Jersey','Inner','Belt','Trousers','Socks','Cleats'):
            ob.select_set(False)
    bpy.ops.export_scene.gltf(use_selection=True,filepath=str(DEST/'clay183.glb'),export_format='GLB',
        export_animations=False,export_yup=True,export_all_vertex_colors=True,
        export_vertex_color='ACTIVE',export_materials='EXPORT',export_skins=True)
    for o in list(C.collection.objects):
        if 'Detail' in o.name or o.name=='Uniform':
            bpy.data.objects.remove(o,do_unlink=True)

def studio():
    world=bpy.data.worlds.new('Studio')
    scene.world=world
    world.color=(.046,.066,.105)
    for p,power,size,c in [((-210,280,310),200,3.25,(1,.9,.81)),((250,180,210),94,2.4,(.7,.81,1)),((90,245,-175),260,1.8,(.8,.9,1))]:
        bpy.ops.object.light_add(type='AREA', location=xyz(p))
        o=C.object
        o.data.energy=power
        o.data.size=size
        o.data.color=c
        o.rotation_euler=(xyz((0,113,0))-o.location).to_track_quat('-Z','Y').to_euler()
    bpy.ops.object.camera_add()
    scene.camera=C.object
    scene.camera.data.type='ORTHO'
    scene.render.image_settings.file_format='PNG'

def view(label,t=0,face=False):
    target=xyz((0,169 if face else 92,0))
    cam=scene.camera
    cam.location=target+xyz((360*sin(radians(t)),4 if face else 21,360*cos(radians(t))))
    cam.rotation_euler=(target-cam.location).to_track_quat('-Z','Y').to_euler()
    cam.data.ortho_scale=.399 if face else 2.04
    scene.render.resolution_x=496 if face else 506
    scene.render.resolution_y=512 if face else 860
    scene.render.filepath=str(REVIEW/(label+'.png'))
    bpy.ops.render.render(write_still=True)

if '--preview' not in sys.argv:
    export()
for o in objects:
    o.hide_render=o.name not in in_game
    o.hide_set(o.hide_render)
studio()
view('front')
view('head',18,True)
if '--preview' not in sys.argv:
    bpy.ops.wm.save_as_mainfile(filepath=str(HERE/'clay183.blend'),compress=True)
    for angle in range(45,360,45):
        view('turn%03d'%angle,angle)
