import base64, os, sys
out = sys.argv[1]
os.chdir(out)
d = open('index.pck', 'rb').read()
open('pck.js', 'w').write('window.__PCK="' + base64.b64encode(d).decode() + '";\n')
shim = r'''<script src="pck.js"></script>
<script>
// index.pck comes from pck.js; the engine binary is served in two parts and joined here.
{const f0=window.fetch.bind(window);window.fetch=async(u,o)=>{const s=String(u&&u.url||u);if(/index\.pck(\?|$)/.test(s)){const t=atob(window.__PCK),a=new Uint8Array(t.length);for(let i=0;i<t.length;i++)a[i]=t.charCodeAt(i);return new Response(a,{status:200,headers:{'Content-Type':'application/octet-stream','Content-Length':String(a.length)}})}if(/index\.wasm(\?|$)/.test(s)){const parts=await Promise.all(['index.part0.wasm','index.part1.wasm'].map(n=>f0(n).then(r=>{if(!r.ok)throw new Error('load '+n);return r.arrayBuffer()})));const b=new Blob(parts,{type:'application/wasm'});return new Response(b,{status:200,headers:{'Content-Type':'application/wasm','Content-Length':String(b.size)}})}return f0(u,o)}}
</script>
		<script src="index.js"></script>'''
s = open('index.html').read()
s = s.replace('\t\t<script src="index.js"></script>', shim, 1)
s = s.replace('<title>Prospect</title>', '<title>Prospect</title>\n\t\t<meta name="claude:search" content="Prospect is a petroleum-geology puzzle game prototype. You read a synthetic seismic section and basin history, choose where to drill exploration wells, and see whether you find oil or a dry hole. It plays like a run-based exploration career where money carries between prospects.">', 1)
open('index.html', 'w').write(s)
