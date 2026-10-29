"""Generated synthetic EPUBs only; never consumes books or user data."""
from pathlib import Path
import zipfile, sys, struct, warnings
root=Path(sys.argv[1]);root.mkdir(parents=True,exist_ok=True)
container='<container xmlns="urn:oasis:names:tc:opendocument:xmlns:container"><rootfiles><rootfile full-path="OPS/book.opf" media-type="application/oebps-package+xml"/></rootfiles></container>'
opf='''<package xmlns="http://www.idpf.org/2007/opf" version="3.0"><metadata xmlns:dc="http://purl.org/dc/elements/1.1/"><dc:title>Synthetic 算法</dc:title></metadata><manifest><item id="b" href="b.xhtml" media-type="application/xhtml+xml"/><item id="a" href="a.xhtml" media-type="application/xhtml+xml"/><item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/></manifest><spine><itemref idref="a"/><itemref idref="nav" linear="no"/><itemref idref="b"/></spine></package>'''
a='''<html xmlns="http://www.w3.org/1999/xhtml"><head><title>A</title><style>.gone { display: none; }</style></head><body><h1>第一章 Search</h1><p>English 中文</p><pre>def search():\n    midpoint = 2\n    return midpoint</pre><script>REMOTE SECRET</script><form>FORM SECRET</form><p hidden="hidden">HIDDEN SECRET</p><p class="gone">CSS SECRET</p><p style="visibility:hidden">STYLE SECRET</p><img src="https://invalid.example/image"/><a href="https://invalid.example/page">local link text</a></body></html>'''
b='<html xmlns="http://www.w3.org/1999/xhtml"><body><h2>Second chapter</h2><p>Second in spine</p></body></html>'
base=[('mimetype','application/epub+zip'),('META-INF/container.xml',container),('OPS/book.opf',opf),('OPS/a.xhtml',a),('OPS/b.xhtml',b),('OPS/nav.xhtml','<html xmlns="http://www.w3.org/1999/xhtml"><body><nav>Navigation boilerplate</nav></body></html>')]
def write(name, entries):
 with warnings.catch_warnings():
  warnings.simplefilter('ignore')
  with zipfile.ZipFile(root/(name+'.epub'),'w',compression=zipfile.ZIP_DEFLATED) as z:
   for path, text in entries:z.writestr(path,text)
def replace(path,text):return [(p,text if p==path else t) for p,t in base]
write('ordered',base)
for name,path in [('traversal','../escape'),('absolute','/escape'),('dot','OPS/./escape'),('backslash','OPS\\escape'),('ambiguous','OPS/A.xhtml')]:write(name,base+[(path,'bad')])
write('duplicate',base+[('OPS/a.xhtml',a)])
write('missing',[(p,t) for p,t in base if p!='OPS/b.xhtml'])
write('malformed',replace('OPS/book.opf','<package>'))
write('badspine',replace('OPS/book.opf',opf.replace('idref="b"','idref="missing"')))
write('remote',replace('OPS/book.opf',opf.replace('href="a.xhtml"','href="https://invalid.example/a.xhtml"')))
write('escaping',replace('OPS/book.opf',opf.replace('href="a.xhtml"','href="../../escape.xhtml"')))
write('unsupported',replace('OPS/a.xhtml',a.replace('<pre>','<svg><text>diagram</text></svg><pre>')))
write('empty',replace('OPS/a.xhtml','<html xmlns="http://www.w3.org/1999/xhtml"><body/></html>'))
write('entity',replace('OPS/a.xhtml','<!DOCTYPE html [<!ENTITY xxe SYSTEM "file:///etc/passwd">]><html><body><p>&xxe;</p></body></html>'))
write('large',replace('OPS/a.xhtml','<html xmlns="http://www.w3.org/1999/xhtml"><body><pre>'+('中🙂 \n'*4000)+'</pre></body></html>'))
write('font',replace('OPS/book.opf',opf.replace('</manifest>','<item id="font" href="font.otf" media-type="font/otf"/></manifest>'))+[('META-INF/encryption.xml','<encryption xmlns="urn:oasis:names:tc:opendocument:xmlns:container"><EncryptedData xmlns="http://www.w3.org/2001/04/xmlenc#"><EncryptionMethod Algorithm="http://www.idpf.org/2008/embedding"/><CipherData><CipherReference URI="OPS/font.otf"/></CipherData></EncryptedData></encryption>'),('OPS/font.otf','fake font')])
write('drm',base+[('META-INF/encryption.xml','<encryption><EncryptedData><CipherData><CipherReference URI="OPS/a.xhtml"/></CipherData></EncryptedData></encryption>')])
write('symlink',base)
with zipfile.ZipFile(root/'symlink.epub','a') as z:
 info=zipfile.ZipInfo('OPS/link');info.create_system=3;info.external_attr=(0o120777<<16);z.writestr(info,'a.xhtml')
write('encryptedzip',base)
p=root/'encryptedzip.epub';data=bytearray(p.read_bytes());pos=data.find(b'PK\x01\x02');struct.pack_into('<H',data,pos+8,struct.unpack_from('<H',data,pos+8)[0]|1);p.write_bytes(data)
write('badcrc',base)
p=root/'badcrc.epub';data=bytearray(p.read_bytes());pos=data.find(b'PK\x01\x02');struct.pack_into('<I',data,pos+16,0);p.write_bytes(data)
(root/'wrong.txt').write_text('synthetic text')

# A real zero-page PDF; PDFKit's writer materializes a blank page for an empty PDFDocument.
objects=[b'<< /Type /Catalog /Pages 2 0 R >>',b'<< /Type /Pages /Count 0 /Kids [] >>']
pdf=bytearray(b'%PDF-1.4\n');offsets=[]
for i,obj in enumerate(objects,1):offsets.append(len(pdf));pdf+=str(i).encode()+b' 0 obj\n'+obj+b'\nendobj\n'
xref=len(pdf);pdf+=b'xref\n0 3\n0000000000 65535 f \n'
for offset in offsets:pdf+=f'{offset:010} 00000 n \n'.encode()
pdf+=b'trailer\n<< /Size 3 /Root 1 0 R >>\nstartxref\n'+str(xref).encode()+b'\n%%EOF\n'
(root/'zero.pdf').write_bytes(pdf)
write('whitespace',replace('OPS/a.xhtml','<html xmlns="http://www.w3.org/1999/xhtml"><body><pre>begin'+(' '*16000)+'end</pre></body></html>'))
write('compoundhidden',replace('OPS/a.xhtml',a.replace('.gone { display: none; }','div.outer p.gone { display: none; }').replace('<p class="gone">CSS SECRET</p>','<div class="outer"><p class="gone">CSS SECRET</p></div>')))
write('duplicateattributes',replace('OPS/a.xhtml',a.replace('<body>','<body id="one" ID="two">')))
write('entityutf16',replace('OPS/a.xhtml','<?xml version="1.0" encoding="UTF-16"?><!DOCTYPE html [<!ENTITY boom "expanded">]><html><body><p>&boom;</p></body></html>'.encode('utf-16')))
write('lying',replace('OPS/a.xhtml','<html xmlns="http://www.w3.org/1999/xhtml"><body><pre>'+('中🙂 \n'*4000)+'</pre></body></html>'))
p=root/'lying.epub';data=bytearray(p.read_bytes());pos=0
while True:
 pos=data.find(b'PK\x01\x02',pos)
 if pos<0:break
 n=struct.unpack_from('<H',data,pos+28)[0]
 if data[pos+46:pos+46+n]==b'OPS/a.xhtml':
  local=struct.unpack_from('<I',data,pos+42)[0];struct.pack_into('<I',data,pos+24,100);struct.pack_into('<I',data,local+22,100)
 pos+=46+n
p.write_bytes(data)
# Matching forged header CRCs force verification of ZIPFoundation's actual streamed checksum.
p=root/'badcrc.epub';data=bytearray(p.read_bytes());local=struct.unpack_from('<I',data,data.find(b'PK\x01\x02')+42)[0];struct.pack_into('<I',data,local+14,0);p.write_bytes(data)
write('entityutf16nobom',replace('OPS/a.xhtml','<?xml version="1.0" encoding="UTF-16LE"?><!DOCTYPE html [<!ENTITY boom "expanded">]><html><body><p>&boom;</p></body></html>'.encode('utf-16-le')))
nav='<html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops"><body><nav epub:type="toc"><ol><li><a href="a.xhtml#start">Navigation first</a></li><li><a href="b.xhtml">Navigation second</a></li></ol></nav></body></html>'
write('navtitles',replace('OPS/nav.xhtml',nav))
ncx='<ncx xmlns="http://www.daisy.org/z3986/2005/ncx/"><navMap><navPoint id="a"><navLabel><text>NCX first</text></navLabel><content src="a.xhtml#start"/></navPoint><navPoint id="b"><navLabel><text>NCX second</text></navLabel><content src="b.xhtml"/></navPoint></navMap></ncx>'
write('ncxtitles',replace('OPS/book.opf',opf.replace('version="3.0"','version="2.0"').replace('</manifest>','<item id="ncx" href="toc.ncx" media-type="application/x-dtbncx+xml"/></manifest>').replace('<spine>','<spine toc="ncx">'))+[('OPS/toc.ncx',ncx)])
withcss=opf.replace('</manifest>','<item id="css" href="only.css" media-type="text/css"/></manifest>')
write('unusedcss',replace('OPS/book.opf',withcss)+[('OPS/only.css','p { display:none; }')])
write('linkedcss',[(p,(withcss if p=='OPS/book.opf' else a.replace('<style>','<link rel="stylesheet" href="only.css"/><style>') if p=='OPS/a.xhtml' else t)) for p,t in base]+[('OPS/only.css','p { display:none; }')])
write('remotecss',replace('OPS/a.xhtml',a.replace('<style>','<link rel="stylesheet" href="https://invalid.example/remote.css"/><style>')))
write('bothnavigation',[(p,(opf.replace('</manifest>','<item id="ncx" href="toc.ncx" media-type="application/x-dtbncx+xml"/></manifest>') if p=='OPS/book.opf' else nav if p=='OPS/nav.xhtml' else t)) for p,t in base]+[('OPS/toc.ncx',ncx)])
write('prettyspine',replace('OPS/book.opf',opf.replace('<spine>','<spine>\n  ').replace('/><itemref','/>\n  <itemref').replace('</spine>','\n</spine>')))
write('spinetext',replace('OPS/book.opf',opf.replace('<spine>','<spine>unexpected text')))
write('spineelement',replace('OPS/book.opf',opf.replace('<spine>','<spine><unexpected/>')))
def visibility_fixture(name,css='',inline='',extrahead=''):
 html='<html xmlns="http://www.w3.org/1999/xhtml"><head><style>'+css+'</style>'+extrahead+'</head><body><p>Retained paragraph</p><p id="target" class="chapter" style="'+inline+'">Visible chapter text</p></body></html>'
 write(name,replace('OPS/a.xhtml',html))
visibility_fixture('csslater','.chapter { display:none; } .chapter { display:block; }')
visibility_fixture('cssinline','.chapter { display:none; }','display:block')
visibility_fixture('cssspecificity','#target { display:block; } .chapter { display:none; }')
visibility_fixture('cssdeclarations','.chapter { display:none; display:block; }')
visibility_fixture('cssexact','.chapter { --custom-display:none; font-family:"display:none"; }','x-visibility:hidden; --display:none')
visibility_fixture('cssmedia','@media print { .chapter { display:none; } }')
visibility_fixture('csssupports','@supports (display:grid) { .chapter { display:none; } }')
visibility_fixture('cssvar','.chapter { display:none; display:var(--mode); }')
visibility_fixture('cssall','.chapter { display:none; all:initial; }')
visibility_fixture('cssvisibilityoverride','.chapter { visibility:hidden; }','visibility:visible')
visibility_fixture('cssimportant','.chapter { display:none!important; display:block; }','display:block')
visibility_fixture('cssinlineimportant','.chapter { display:none!important; }','display:block ! important')
visibility_fixture('cssmediatag','',extrahead='<style media="print">.chapter { display:none; }</style>')
# The later linked sheet must beat the earlier style element at equal specificity.
orderhtml='<html xmlns="http://www.w3.org/1999/xhtml"><head><style>.chapter { display:none; }</style><link rel="stylesheet" href="only.css"/></head><body><p>Retained paragraph</p><p class="chapter">Visible chapter text</p></body></html>'
write('cssdocumentorder',[(p,(withcss if p=='OPS/book.opf' else orderhtml if p=='OPS/a.xhtml' else t)) for p,t in base]+[('OPS/only.css','.chapter { display:block; }')])
# Three physical pages whose printed labels are ii, iii and iv.
objects=[b'<< /Type /Catalog /Pages 2 0 R /PageLabels << /Nums [0 << /S /r /St 2 >>] >> >>', b'<< /Type /Pages /Count 3 /Kids [3 0 R 4 0 R 5 0 R] >>']+[b'<< /Type /Page /Parent 2 0 R /MediaBox [0 0 400 400] /Resources << >> >>']*3
pdf=bytearray(b'%PDF-1.4\n');offsets=[]
for i,obj in enumerate(objects,1):offsets.append(len(pdf));pdf+=str(i).encode()+b' 0 obj\n'+obj+b'\nendobj\n'
xref=len(pdf);pdf+=f'xref\n0 {len(objects)+1}\n0000000000 65535 f \n'.encode()
for offset in offsets:pdf+=f'{offset:010} 00000 n \n'.encode()
pdf+=f'trailer\n<< /Size {len(objects)+1} /Root 1 0 R >>\nstartxref\n{xref}\n%%EOF\n'.encode()
(root/'labels.pdf').write_bytes(pdf)
