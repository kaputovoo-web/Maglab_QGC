// DOM controls only. No vehicle command endpoints. Only visual preferences are persisted.
(function (global) {
    'use strict';
    const defaults={quality:1,style:'clear',water:true,reflection:true,grid:true,floor:true,fog:1,wave:.15,opacity:1,
        attitude:true,aircraft:true,track:true,route:true,waypoints:true,home:true,projection:true,sensors:false,
        chart:true,centerMap:true,photoLayer:true,candidateLayer:true,peaks:true,legend:true,objects:true,ship:true,target:true,stats:false,
        threshold:10,draft:2.15,shipSpeed:.12,shipHeading:110,shipLon:120.40030,shipLat:35.79982,
        targetLon:120.399867,targetLat:35.799928};
    // Native select popups can be clipped or hidden behind the Qt Quick host.
    // Keep the original selects as the model and render one viewport-level list.
    function installMenus() {
        if(!document.body?.appendChild || !document.querySelectorAll)return ()=>{};
        const list=document.createElement('div'), triggers=new Map();
        list.className='choiceMenu';
        list.hidden=true;
        list.setAttribute('role','listbox');
        const stage=document.getElementById('stage');
        stage.appendChild(list);
        const drawer=document.getElementById('drawer');
        let anchor=null,scrollTop=0;
        function close() {
            anchor?.setAttribute('aria-expanded','false');
            anchor=null;
            list.hidden=true;
            list.replaceChildren();
        }
        function sync() {
            if(anchor && !anchor.getClientRects().length)close();
            for(const [input,button] of triggers) {
                button.textContent=input.selectedOptions[0]?.textContent||'—';
                button.disabled=input.disabled;
            }
        }
        function open(input,button) {
            const toggle=anchor===button;
            close();
            if(toggle)return;
            anchor=button;
            scrollTop=drawer.scrollTop;
            button.setAttribute('aria-expanded','true');
            for(const option of input.options) {
                if(option.hidden)continue;
                const item=document.createElement('button');
                item.type='button';
                item.textContent=option.textContent;
                item.disabled=option.disabled;
                item.setAttribute('role','option');
                item.setAttribute('aria-selected',String(option.selected));
                item.onclick=()=>{
                    close();
                    input.value=option.value;
                    input.dispatchEvent(new Event('change',{bubbles:true}));
                    sync();
                    button.focus({preventScroll:true});
                };
                list.appendChild(item);
            }
            const box=button.getBoundingClientRect(), origin=stage.getBoundingClientRect();
            const scale=global.visualViewport?.scale||1;
            const rect={left:(box.left-origin.left)*scale,right:(box.right-origin.left)*scale,
                top:(box.top-origin.top)*scale,bottom:(box.bottom-origin.top)*scale,width:box.width*scale};
            const below=innerHeight-rect.bottom-10;
            list.hidden=false;
            list.style.minWidth=rect.width+'px';
            const up=below<list.scrollHeight+8 && rect.top>below;
            list.style.maxHeight=Math.max(40,up?rect.top-10:below)+'px';
            const left=rect.left>innerWidth/2?rect.right-list.offsetWidth:rect.left;
            list.style.left=Math.max(5,Math.min(left,innerWidth-list.offsetWidth-5))+'px';
            const top=up?rect.top-list.offsetHeight-4:rect.bottom+4;
            list.style.top=Math.max(5,Math.min(top,innerHeight-list.offsetHeight-5))+'px';
            (list.querySelector('[aria-selected=true]:enabled')||list.querySelector(':enabled'))?.focus();
        }
        for(const input of document.querySelectorAll('select')) {
            const button=document.createElement('button');
            button.type='button';
            button.className='choice';
            button.setAttribute('aria-haspopup','listbox');
            button.setAttribute('aria-expanded','false');
            button.setAttribute('aria-label',input.getAttribute('aria-label')||input.parentElement.firstChild.textContent);
            input.before(button);
            input.hidden=true;
            button.onclick=()=>open(input,button);
            triggers.set(input,button);
        }
        document.addEventListener('pointerdown',e=>{
            if(anchor && !list.contains(e.target) && !anchor.contains(e.target))close();
        },true);
        document.addEventListener('keydown',e=>{
            if(!anchor)return;
            if(e.key==='Tab'){close();return;}
            if(!['Escape','ArrowUp','ArrowDown'].includes(e.key))return;
            e.preventDefault();
            e.stopPropagation();
            if(e.key==='Escape'){anchor.focus();close();return;}
            const items=Array.from(list.querySelectorAll('button:enabled'));
            items[(items.indexOf(document.activeElement)+(e.key==='ArrowUp'?-1:1)+items.length)%items.length]?.focus();
        },true);
        drawer.addEventListener('scroll',()=>{if(drawer.scrollTop!==scrollTop)close();});
        global.addEventListener('resize',close);
        sync();
        return sync;
    }

    function create(T,scene,renderer,api) {
        const el=id=>document.getElementById(id);
        const o={...defaults}, prefs={};
        const selectedChannels={scalar:'d',vector:'d'};
        const system=s=>(s.channels.ax?'vector':'scalar')+(s.channels.itl?'-itl':s.channels.amc?'-amc':'');
        let channelList=null;
        const map=global.MagTwinMap.create(T,scene,el,api);
        let lastSurvey=null, lastRange=null, lastMid=null, lastSource='', lastLegend='';
        let frames=0, started=performance.now(), prior=started, interval=[], maxFrame=0, lastInfo=0;
        try {
            const saved=JSON.parse(localStorage.getItem('maglab.twin.display.v3')||'{}');
            for(const key of Object.keys(o))if(typeof saved[key]===typeof o[key])o[key]=saved[key];
            if(![0,1,2].includes(o.quality))o.quality=1;
            for(const key of ['reading','profile','curtain','surface','map','contours','reverse','zero'])
                if(typeof saved.survey?.[key]==='boolean')prefs[key]=saved.survey[key];
            if(typeof saved.survey?.fill==='boolean')prefs.fill=saved.survey.fill;
            if(saved.magColors===1 && global.MagTwinCharts.palettes[saved.survey?.palette])
                prefs.palette=saved.survey.palette;
        } catch (_) { /* WebEngine private profile */ }
        const survey=()=>api.survey();
        function save() {
            try { localStorage.setItem('maglab.twin.display.v3',JSON.stringify({...o,magColors:1,survey:prefs})); } catch (_) {}
        }
        renderer.setPixelRatio(Math.min(devicePixelRatio||1,[1,1.5,2][o.quality]));
        const syncMenus=installMenus();
        const bindings=[];
        function set(key,value,mag) {
            if(mag) {
                if(key==='channel')selectedChannels[system(survey())]=value;
                else prefs[key]=value;
                survey().configure({[key]:value});
            } else {
                if(key==='style'||key==='target')map.close();
                if(key==='targetLon'||key==='targetLat')map.resetDemo();
                o[key]=value;
                if(key==='quality') renderer.setPixelRatio(Math.min(devicePixelRatio||1,[1,1.5,2][value]));
            }
            save();
            refresh();
        }
        function refresh() {
            for(const update of bindings) update();
            const s=survey();
            const n=s.options.levels, table=global.MagTwinCharts.lut(s.options.palette,s.options.reverse,n);
            const stops=Array.from({length:n},(_,i)=>
                'rgb('+table.slice(3*i,3*i+3).join(',')+') '+(100*i/n)+'% '+(100*(i+1)/n)+'%');
            el('gradient').style.background='linear-gradient(90deg,'+stops.join(',')+')';
            syncMenus();
            el('currentScene').textContent=el('sceneMode').selectedOptions?.[0]?.textContent||'';
            el('currentStyle').textContent=el('style').selectedOptions?.[0]?.textContent||'';
        }
        function syncChannels(s) {
            if(channelList===s.channels)return;
            channelList=s.channels;
            const input=el('channel'), vector=!!s.channels.ax;
            input.textContent='';
            for(const [key,name] of Object.entries(channelList)){
                const option=document.createElement('option');
                option.value=key;
                option.textContent=key==='d'?(vector?'模长差 · '+name:'D · S₁ − S₂'):name;
                input.appendChild(option);
            }
            el('channelMode').textContent=vector?'矢量 · 原始轴':'标量通道';
            const channel=selectedChannels[system(s)]??(s.channels.itl?'itl':s.channels.amc?'amc':'d');
            if(s.options.channel!==channel)s.configure({channel});
            input.value=s.options.channel;
            syncMenus();
        }
        function changeSurvey() {
            lastSurvey=survey();
            lastSurvey.configure(prefs);
            channelList=null;
            syncChannels(lastSurvey);
            map.reset();
            refresh();
        }
        function bind(input,key,mag,numeric,output) {
            const get=()=>mag?survey().options[key]:o[key];
            const check=input.type==='checkbox';
            input.onchange=()=>set(key,check?input.checked:numeric?Number(input.value):input.value,mag);
            if(output)input.oninput=()=>output.textContent=input.value;
            bindings.push(()=>{
                if(check)input.checked=get();else input.value=get();
                if(output)output.textContent=get();
            });
        }
        function checks(id,items,mag=false) {
            const box=el(id);
            box.classList.add('checks');
            for(const [key,name] of Object.entries(items)){
                const label=document.createElement('label'), input=document.createElement('input');
                input.type='checkbox'; input.id=(mag?"survey-":"view-")+key;
                label.textContent=name;label.appendChild(input);box.appendChild(label);
                bind(input,key,mag);
            }
        }
        function ranges(id,items,mag=false){
            for(const [key,name,min,max,step] of items){
                const label=document.createElement('label'), input=document.createElement('input');
                const output=document.createElement('output');
                label.textContent=name;
                Object.assign(input,{type:'range',min,max,step,id:mag && key==='opacity'?'mapOpacity':key});
                label.appendChild(input);label.appendChild(output);el(id).appendChild(label);
                bind(input,key,mag,true,output);
            }
        }
        checks('flightOptions',{attitude:'姿态仪',aircraft:'机体',track:'实际航迹',route:'规划航线',waypoints:'航点',home:'返航点',sensors:'探头中心',
            projection:'投影线',centerMap:'局部图跟随'});
        checks('magOptions',{reading:'实时标注',profile:'磁场曲线',curtain:'三维幕帘',surface:'海面测线',map:'磁图',contours:'等值线',
            zero:'去基线',fill:'线间插值'},true);
        checks('paletteOptions',{reverse:'色图反转'},true);
        // Labels and projections belong to the viewport, not the survey data.
        checks('fusionOptions',{photoLayer:'照片叠加',candidateLayer:'检测候选'});
        checks('magOptions',{legend:'色棒',peaks:'异常峰值'});
        checks('diagnostics',{stats:'性能统计'});
        checks('seaOptions',{water:'动态海面',reflection:'水面反光',grid:'参考网格',floor:'海底 −120 m',chart:'本地边界'});
        checks('demoOptions',{ship:'船只',target:'模拟异常点',objects:'对象标注'});
        ranges('magRanges',[['offset','偏移 m',0,12,.2],['gain','振幅倍率',.1,3,.1],
            ['radius','线旁邻域 m',1,12,1],['interval','等值间隔',1,25,1],['opacity','磁图透明度',.05,1,.05]],true);
        ranges('magRanges',[['threshold','异常阈值',1,100,1]]);
        ranges('seaRanges',[['fog','海雾',0,2,.1],['wave','浪幅 m',0,.55,.01],['opacity','水面不透明度',0,1,.05]]);
        ranges('demoRanges',[['draft','吃水 m',1,3,.05],['shipSpeed','船速 m/s',0,.5,.01],['shipHeading','船向 °',0,359,1]]);
        for(const [key,title] of [['shipLon','船只经度'],['shipLat','船只纬度'],['targetLon','异常点经度'],['targetLat','异常点纬度']]){
            const label=document.createElement('label'), input=document.createElement('input');
            label.textContent=title+' °';
            const origin=key.endsWith('Lon')?120.4:35.8;
            Object.assign(input,{type:'number',step:.000001,min:origin-.005,max:origin+.005});
            input.onchange=()=>set(key,input.value && input.checkValidity()?+input.value:o[key],false);
            bindings.push(()=>input.value=o[key]);
            label.appendChild(input);el('demoRanges').appendChild(label);
        }
        for(const name of Object.keys(global.MagTwinCharts.palettes)){
            const item=document.createElement('option');
            item.value=item.textContent=name;el('palette').appendChild(item);
        }
        for(const key of ['channel','palette','window','scale'])bind(el(key),key,true,key==='window');
        bind(el('style'),'style',false);
        bind(el('qualityLevel'),'quality',false,true);
        const drawer=el('drawer');
        const tabs=['mag','scene','replay'];
        function switchTab(active){
            for(const name of tabs){
                el(name+'Tab').setAttribute('aria-pressed',String(name===active));
                el(name+'Layers').hidden=name!==active;
            }
            drawer.scrollTop=0;
        }
        for(const name of tabs)el(name+'Tab').onclick=()=>switchTab(name);
        switchTab('mag');
        const modePanel=el('modePanel'), modeToggle=el('modeToggle');
        function showModes(show){
            if(modePanel.hidden === !show)return;
            modePanel.hidden=!show;
            modeToggle.setAttribute('aria-expanded',String(show));
            if(!show && modePanel.contains?.(document.activeElement))modeToggle.focus({preventScroll:true});
        }
        // Only the expanded menu can cross the native instruments. Express its
        // bounds in the same unzoomed coordinates as the Qt overlay.
        function modeBounds(){
            if(modePanel.hidden)return;
            const origin=el('stage').getBoundingClientRect(), scale=global.visualViewport?.scale||1;
            const box=modePanel.getBoundingClientRect();
            const list=document.querySelector?.('.choiceMenu:not([hidden])')?.getBoundingClientRect();
            return {left:(box.left-origin.left)*scale,top:(box.top-origin.top)*scale,
                right:(Math.max(box.right,list?.right??0)-origin.left)*scale,
                bottom:(Math.max(box.bottom,list?.bottom??0)-origin.top)*scale};
        }
        function open(show){
            showModes(false);
            map.close();
            if(show)el('runChoice').hidden=true;
            drawer.hidden=!show;
            el('layers').setAttribute('aria-expanded',String(show));
        }
        modeToggle.onclick=()=>{
            const show=modePanel.hidden;
            if(show){
                open(false);
                el('runChoice').hidden=true;
            }
            showModes(show);
        };
        // Choice lists live on the stage, outside the expanding mode panel.
        document.addEventListener?.('pointerdown',event=>{
            if(!modePanel.hidden && !event.target.closest('#modeHub,.choiceMenu'))showModes(false);
        },true);
        el('layers').onclick=()=>open(drawer.hidden);
        el('close').onclick=()=>open(false);
        el('sceneMode').onchange=e=>api.switchTo(e.target.value);
        el('clear').onclick=()=>{if(el('sceneMode').value==='marine')api.clearReference();survey().reset();map.reset();};
        el('pin').onclick=()=>{survey().pin();set('zero',true,true);};
        el('locate').onclick=()=>{api.focus(survey().latest);open(false);};
        el('lock').onclick=()=>{
            const s=survey();
            if(s.options.scale==='fixed')set('scale','auto',true);
            else set('scale','fixed',true);
        };
        el('legend').ondblclick=()=>set('scale','auto',true);
        el('miniToggle').onclick=()=>{
            const small=el('mini').classList.toggle('small');
            el('miniToggle').textContent=small?'局部图 ▴':'局部图 ▾';
        };
        el('zoomIn').onclick=()=>map.zoom(.5);
        el('zoomOut').onclick=()=>map.zoom(2);
        el('recenter').onclick=()=>{showModes(false);api.recenter();};
        el('mapHome').onclick=()=>set('centerMap',true,false);
        el('locateFusion').onclick=()=>{
            if(o.style==='natural')set('style','clear',false);
            if(map.focusEvidence(false))open(false);
        };
        el('nextCandidate').onclick=()=>{
            if(o.style==='natural')set('style','clear',false);
            if(!o.candidateLayer)set('candidateLayer',true,false);
            open(false);
            map.focusEvidence(true);
        };
        map.bindChart(()=>set('centerMap',false,false));
        function setEvidence(packet){
            map.setEvidence(packet);
            const count=map.count();
            el('fusionSummary').textContent=[packet.corrected,packet.image?'已同步叠加图':'',
                count?count+' 个候选点':''].filter(Boolean).join(' · ');
            el('fusionActions').hidden=!map.hasEvidence();
            el('locateFusion').disabled=!map.hasEvidence();
            el('nextCandidate').disabled=!count;
        }
        for(const id of ['file','geojson'])el(id).onchange=async event=>{
            const input=event.target, file=input.files[0];
            if(!file)return;
            try {
                if(file.size> (id==='file'?40000000:5000000)) throw Error('文件过大，请分区或分段导入');
                const text=await file.text();
                if(id==='file') api.replay({...global.MagTwinReplay.parse(text,el('clockType').value==='seconds'),file:file.name});
                else map.setChart(JSON.parse(text),api.project);
                open(false);
            } catch (e) {el('status').textContent=e.message;}
            input.value='';
        };
        el('pause').onclick=()=>{const r=api.player();if(r)r.playing=!r.playing;};
        el('restart').onclick=()=>{const r=api.player();if(r){r.seek(0);r.playing=true;map.reset();}};
        el('seek').oninput=e=>{const r=api.player();if(r){r.playing=false;r.seek(+e.target.value);map.reset();}};
        el('speed').onchange=e=>{const r=api.player();if(r)r.speed=+e.target.value;};
        el('stop').onclick=()=>api.switchTo('marine');
        global.addEventListener('keydown',event=>{
            if(event.key==='Escape'){
                el('runChoice').hidden=true;
                open(false);
            }
            if(event.target?.matches?.('input, select'))return;
            if(event.key==='Home')api.camera('follow');
        });
        let dockWidth=0, dockHeight=0;
        function viewport(v){
            dockWidth=v.dockWidth||0;
            dockHeight=v.dockHeight||0;
            document.documentElement.style.setProperty('--top',Math.max(52,v.top+3)+'px');
        }
        let recorder=null, detection={available:false};
        function setDetection(update) {
            detection=update;
            refreshRecorder();
        }
        el('detectRun').onclick=e=>{
            if(!e.isTrusted || el('detectRun').hidden || detection.busy || recorder?.active)return;
            if(o.style==='natural')set('style','clear',false);
            if(!o.candidateLayer)set('candidateLayer',true,false);
            console.info('MAGTWIN_DETECT');
        };
        function refreshRecorder() {
            const button=el('capture');
            button.hidden=!recorder || el('sceneMode').value!=='marine';
            if(button.hidden || recorder.active || !recorder.listening)el('runChoice').hidden=true;
            const detect=el('detectRun');
            detect.hidden=button.hidden || recorder?.active || !detection.available;
            detect.disabled=!!detection.busy;
            detect.textContent=detection.busy?'检测中…':detection.error?'检测失败 · 重试':
                detection.count>=0?'YOLO · '+detection.count:'YOLO 检测';
            detect.title=detection.error||'检测本次磁图';
            if(button.hidden)return;
            button.disabled=!recorder.active && !recorder.listening;
            button.textContent=recorder.active?'结束绘图并停录':button.disabled?'航磁未连接':'开始绘图并记录';
            button.setAttribute('aria-pressed',String(recorder.active));
        }
        el('capture').onclick=event=>{
            if(event.isTrusted && recorder && !el('capture').hidden) {
                showModes(false);
                if(!drawer.hidden)open(false);
                if(!recorder.active){
                    if(o.style==='natural')set('style','clear',false);
                    if(!survey().options.map)set('map',true,true);
                }
                if(!recorder.active && (survey().stats.mapped || !el('priorRow').hidden)) {
                    el('runChoice').hidden=!el('runChoice').hidden;
                    return;
                }
                console.info('MAGTWIN_RECORD:'+(recorder.active?'stop':'start'));
            }
        };
        for(const name of ['keepRun','newRun','cancelRun'])el(name).onclick=e=>{
            if(!e.isTrusted || el('runChoice').hidden)return;
            el('runChoice').hidden=true;
            if(name==='cancelRun'||recorder.active||!recorder.listening||el('sceneMode').value!=='marine')return;
            console.info('MAGTWIN_RECORD:'+(name==='keepRun'?'keep':'start'));
        };
        function setSurveySettings(style,active,listening) {
            recorder={active,listening};
            refreshRecorder();
            // Raw values match the default photo map. Keep an explicit baseline choice.
            if(prefs.zero===undefined)prefs.zero=false;
            Object.assign(prefs,style);
            survey().configure({...style,zero:prefs.zero});
            refresh();
        }
        function mode(name,connected) {
            showModes(false);
            el('sceneMode').value=name;
            refreshRecorder();
            el('demo').disabled=connected;
            el('file').disabled=connected;
            el('record').hidden=name!=='replay';
            el('playback').hidden=name!=='replay';
            el('objectsPanel').hidden=name!=='demo';
            el('datum').textContent=name==='demo'?'模拟测线':name==='replay'?'相对首个定位点':'起飞点 0 m · 非实测海图';
            el('tools').hidden=el('mini').hidden=false;
            changeSurvey();
        }
        function draw(state){
            const s=state.survey,p=s.latest;
            const stale=!p || state.ms-p.ms>2000;
            const now=performance.now();
            const frameMs=now-prior;
            prior=now;
            ++frames;
            if(o.stats){interval.push(frameMs);maxFrame=Math.max(maxFrame,frameMs);}
            if(s!==lastSurvey)changeSurvey();
            syncChannels(s);
            state.stale=stale;
            state.settings={...o,map:s.options.map,reading:s.options.reading};
            state.unit=state.demo?'模拟':'nT';
            state.dockWidth=dockWidth;
            state.dockHeight=dockHeight;
            map.draw(state);
            if(now-lastInfo<50 && lastSource===state.source)return;
            lastInfo=now;
            lastSource=state.source;
            if(!state.demo&&!api.player())el('datum').textContent=state.source==='PROBE'?
                '首个定位点为 0 m':'起飞点 0 m · 非实测海图';
            el('source').hidden=!['DEMO','REPLAY','PROBE'].includes(state.source);
            el('source').textContent=el('source').hidden?'':state.source==='PROBE'?'独立探头':state.source;
            el('recenter').disabled=!state.subject && (!p || p.x===undefined);
            const located=p && !stale && p.x!==undefined;
            el('locate').disabled=!located;
            el('pin').disabled=stale;
            const quality=stale?(p?'断流':'等待采样'):!located?'无有效定位':p.recorded===false?'未记录':!p.mapped?'超出底图':'同帧定位';
            el('quality').textContent=quality+' · '+s.stats.received+' 帧'+
                (s.stats.skipped?' · 跳号 '+s.stats.skipped:'')+(s.stats.clockJumps?' · 时钟回退 '+s.stats.clockJumps:'');
            el('quality').title=p?.sensorTime??'';
            el('legend').hidden=!o.legend || o.style==='natural';
            const axes=el('vectorReading');
            axes.hidden=stale || !p?.axes;
            if(!axes.hidden){
                const xyz=start=>p.axes.slice(start,start+3).map(v=>v.toFixed(1)).join('  ');
                axes.textContent='原始 X / Y / Z  ·  nT\n①  '+xyz(0)+'\n②  '+xyz(3);
            }
            el('quantity').textContent=s.label+'  '+state.unit;
            const y=p?s.value(p):0;
            el('value').textContent=stale?quality:((y<0?'':'+')+y.toFixed(2)+(located?'':' · 无定位')+(Math.abs(y-s.mid)>s.range?' · 限幅':''));
            el('lock').textContent=({fixed:'固定',auto:'自动',p95:'P95'})[s.options.scale];
            el('cursor').hidden=stale;
            el('cursor').style.left=T.MathUtils.clamp(50+50*(y-s.mid)/(s.range||1),0,100)+'%';
            if(lastLegend!==s.label || lastRange!==s.range || lastMid!==s.mid) {
                lastRange=s.range;lastMid=s.mid;lastLegend=s.label;
                for(const [id,n] of [['low',-1],['mid',0],['high',1]])el(id).textContent=(s.mid+s.range*n).toFixed(2);
            }
            const player=api.player();
            if(player?.skipped)el('quality').textContent+=' · 跳过 '+player.skipped+' 行';
            if(player){
                el('pause').textContent=player.playing?'暂停':'播放';
                el('seek').max=player.duration;
                el('seek').value=player.time;
                el('elapsed').textContent=(player.time/1000).toFixed(1)+' s';
            }
            const n=Math.min(50,s.history.length);
            const span=n>1?p.ms-s.history.at(-n).ms:0;
            const rate=span>0?(n-1)*1000/span:null;
            console.log('MAGTWIN_HUD:'+JSON.stringify({...state.frame,source:state.source,
                attitudeVisible:o.attitude,modeBounds:modeBounds(),
                reviewOpen:!el('review').hidden,panelOpen:!drawer.hidden || !el('review').hidden,rate:stale?null:rate,mag:stale?quality:(p.vector?'VEC':'S1/S2'),valid:!!state.subject}));
            el('stats').hidden=!o.stats;
            if(now-started>=1000) {
                if(o.stats&&interval.length) {
                    interval.sort((a,b)=>a-b);
                    const info=renderer.info;
                    el('stats').textContent='FPS '+(frames*1000/(now-started)).toFixed(1)+'  MIN '+(1000/Math.max(1,maxFrame)).toFixed(1)+'  P95 '+interval[Math.floor(interval.length*.95)].toFixed(1)+' ms'+
                        '\nDraw '+info.render.calls+'  Tri '+info.render.triangles+'\nGeo '+info.memory.geometries+'  Tex '+info.memory.textures+
                        '\nMAG '+s.history.length+' / 16384   '+(p?Math.round(state.ms-p.ms):'—')+' ms'+
                        '\nDrop '+(s.stats.rejected+s.stats.skipped+s.stats.reordered);
                }
                frames=0;started=now;interval=[];maxFrame=0;
            }
        }
        return {o,draw,viewport,mode,map,setDetection,setSurveySettings,setEvidence,detect:()=>set('style','clear',false),close:()=>open(false)};
    }
    global.MagTwinScene={create};
})(window);
