import asyncio, json, sys, websockets

async def debug():
    # Get current page ws url dynamically
    import urllib.request
    pages = json.loads(urllib.request.urlopen('http://localhost:9222/json').read())
    ws_url = None
    for p in pages:
        if p.get('type') == 'page':
            ws_url = p['webSocketDebuggerUrl']
            break
    print(f'Connecting to: {ws_url}')
    
    async with websockets.connect(ws_url, max_size=10*1024*1024) as ws:
        msg_id = 0
        async def evaluate(expr):
            nonlocal msg_id
            msg_id += 1
            await ws.send(json.dumps({"id":msg_id,"method":"Runtime.evaluate","params":{"expression":expr}}))
            resp = json.loads(await ws.recv())
            return resp.get('result',{}).get('result',{}).get('value','ERROR: '+json.dumps(resp.get('result',{}).get('result',{})))

        # 1. VERIFY: check backdrop-filter is gone
        print("=== VERIFY: backdrop-filter & blur elements (should be empty or none) ===")
        r = await evaluate("(function(){const r=[];document.querySelectorAll('*').forEach(el=>{const s=getComputedStyle(el);const bf=s.backdropFilter;const f=s.filter;if((bf&&bf!=='none')||(f&&f!=='none')){const rect=el.getBoundingClientRect();r.push({tag:el.tagName,cls:el.className.toString().slice(0,120),bf:bf,filter:f,bg:s.background.slice(0,100),w:Math.round(rect.width),h:Math.round(rect.height),x:Math.round(rect.x),y:Math.round(rect.y),pos:s.position,z:s.zIndex});}});return JSON.stringify(r,null,2);})()")
        print(r)

        # 2. VERIFY: check body background is opaque
        print("\n=== VERIFY: Body background (should be opaque) ===")
        r = await evaluate("(function(){const body=document.body;const s=getComputedStyle(body);return JSON.stringify({bg:s.backgroundColor,bgFull:s.background.slice(0,200)},null,2);})()")
        print(r)

        # 3. Find the suggestion cards area at bottom
        print("\n=== DEEP: Bottom area elements (suggestion cards) ===")
        r = await evaluate("(function(){const vh=window.innerHeight;const r=[];document.querySelectorAll('*').forEach(el=>{const rect=el.getBoundingClientRect();if(rect.top>vh*0.6&&rect.width>100&&rect.height>30){const s=getComputedStyle(el);r.push({tag:el.tagName,cls:el.className.toString().slice(0,120),bg:s.backgroundColor.slice(0,60),color:s.color.slice(0,60),opacity:s.opacity,visibility:s.visibility,overflow:s.overflow,x:Math.round(rect.x),y:Math.round(rect.y),w:Math.round(rect.width),h:Math.round(rect.height)});}});return JSON.stringify(r.slice(0,30),null,2);})()")
        print(r)

        # 4. Check for any -webkit- prefixed properties that might render differently
        print("\n=== DEEP: Elements with clip-path or mask ===")
        r = await evaluate("(function(){const r=[];document.querySelectorAll('*').forEach(el=>{const s=getComputedStyle(el);const cp=s.clipPath;const wcp=s.webkitClipPath;const m=s.mask||s.webkitMask;if((cp&&cp!=='none')||(wcp&&wcp!=='none')||(m&&m!=='none')){const rect=el.getBoundingClientRect();r.push({tag:el.tagName,cls:el.className.toString().slice(0,80),clipPath:cp,webkitClipPath:wcp,mask:(m||'').slice(0,80),w:Math.round(rect.width),h:Math.round(rect.height)});}});return JSON.stringify(r.slice(0,20),null,2);})()")
        print(r)

        # 5. Get GPU/rendering info from chrome
        print("\n=== Chrome GPU info ===")
        r = await evaluate("(function(){return JSON.stringify({gpu:navigator.gpu?'available':'not available',renderer:document.createElement('canvas').getContext('webgl')?(function(){var c=document.createElement('canvas');var gl=c.getContext('webgl');var ext=gl.getExtension('WEBGL_debug_renderer_info');return ext?{vendor:gl.getParameter(ext.UNMASKED_VENDOR_WEBGL),renderer:gl.getParameter(ext.UNMASKED_RENDERER_WEBGL)}:'no ext'})():'no webgl',devicePixelRatio:window.devicePixelRatio,screen:{w:screen.width,h:screen.height},inner:{w:window.innerWidth,h:window.innerHeight}},null,2);})()")
        print(r)

        # 6. Full page structure with more depth
        print("\n=== Page Structure (depth 6) ===")
        r = await evaluate("(function(){function s(el,d){if(d>6)return'';const t=el.tagName;const c=el.className?'.'+el.className.toString().split(' ').slice(0,3).join('.'):'';const i=el.id?'#'+el.id:'';const r=el.getBoundingClientRect();const st=getComputedStyle(el);const p='  '.repeat(d);let res=p+'<'+t+i+c+'> '+Math.round(r.width)+'x'+Math.round(r.height)+' bg='+st.backgroundColor.slice(0,30)+' pos='+st.position+'\\n';for(const ch of el.children){res+=s(ch,d+1);}return res;}return s(document.body,0).substring(0,8000);})()")
        print(r)

asyncio.run(debug())
