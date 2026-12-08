from pathlib import Path
import runpy,json,hashlib
from PIL import Image,ImageDraw
import numpy as np
from scipy import ndimage as ndi
ROOT=Path(__file__).resolve().parents[1]
helpers=runpy.run_path(str(ROOT/'scripts/prepare-resources.py'))
sheet=Image.open('/Users/duynguyen/.codex/generated_images/01a130df-e747-7641-a636-56fa27fa2058/exec-f6df5685-6bc5-49fc-b7b1-ab82a8fbd59d.png').convert('RGBA')
names=['coffee','writing','thinking','strolling','flowers','sleeping']
dest=ROOT/'Resources/MascotActivities'
preview=Image.new('RGB',(1200,640),'#172434');draw=ImageDraw.Draw(preview)
for i,name in enumerate(names):
 row,col=divmod(i,3)
 box=(round(col*sheet.width/3),round(row*sheet.height/2),round((col+1)*sheet.width/3),round((row+1)*sheet.height/2))
 cutout=sheet.crop(box)
 # Retain the generated alpha and trim only faint background haze; nearby
 # character details stay connected through the soft anti-aliased edges.
 data=np.array(cutout)
 data[:,:,3][data[:,:,3]<12]=0
 cutout=Image.fromarray(data)
 bounds=cutout.getbbox();assert bounds and bounds[0]>1 and bounds[2]<cutout.width-5, (name,bounds)
 result=helpers['fit'](cutout,(621,783),margin=24)
 result.save(dest/f'{name}.png')
 thumb=result.copy();thumb.thumbnail((350,270));preview.paste(thumb,(col*400+(400-thumb.width)//2,row*320+10),thumb)
 draw.text((col*400+20,row*320+294),name,fill='white')
preview.save(ROOT/'docs/assets/mascot-activities-preview.png')
manifest={'version':1,'poses':names,'canvas':[621,783],'purpose':'UI pose images and artistic reference; not a trained Vision model','files':{p.name:hashlib.sha256(p.read_bytes()).hexdigest() for p in sorted(dest.glob('*.png'))}}
(dest/'manifest.json').write_text(json.dumps(manifest,indent=2)+'\n')
print('Prepared six complete pose images with transparent background')
