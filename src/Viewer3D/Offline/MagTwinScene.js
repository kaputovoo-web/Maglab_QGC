// DOM controls only. No vehicle command endpoints. Only visual preferences are persisted.
(function (global) {
    'use strict';
    const defaults={quality:1,style:'clear',water:true,reflection:true,grid:true,floor:true,fog:1,wave:.15,opacity:1,
        attitude:true,flightTapes:true,aircraft:true,track:true,route:true,waypoints:true,home:true,pad:true,projection:true,sensors:false,
        chart:true,centerMap:true,photoLayer:true,candidateLayer:true,peaks:true,legend:true,objects:true,target:true,stats:false,
        tailAngle:28,mcJre:false,trackProbe:'a',trackEllipse:true,trackCompare:true,trackReadout:true,
        detectorEnabled:true,detector:'threshold',obfScale:10,obfMin:2,signal:true,signalSmall:false,signalSeconds:15,
        threshold:10};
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
        const system=s=>api.simulation()?'simulation':(s.channels.ax?'vector':'scalar')+(s.channels.itl?'-itl':s.channels.amc?'-amc':'');
        let channelList=null;
        const map=global.MagTwinMap.create(T,scene,el,api);
        let lastSurvey=null, lastRange=null, lastMid=null, lastSource='', lastLegend='';
        let frames=0, started=performance.now(), prior=started, interval=[], maxFrame=0, lastInfo=0;
        const storageKey='maglab.twin.display.v3';
        // Only restore presentation options. Never deserialize samples, file paths,
        // recording state or a request to start the simulator.
        function restore(saved) {
            if(!saved || typeof saved!=='object' || Array.isArray(saved))return;
            const ranges={fog:[0,2],wave:[0,.55],opacity:[0,1],tailAngle:[12,42],threshold:[1,100],
                obfScale:[3,40],obfMin:[.5,20]};
            const choices={quality:[0,1,2],style:['natural','clear','analysis'],trackProbe:['a','b'],
                detector:['threshold','obf'],signalSeconds:durations};
            function readRanges(src,dst,spec) {
                for(const [key,[lo,hi]] of Object.entries(spec)){
                    const v=src[key];
                    if(Number.isFinite(v) && v>=lo && v<=hi)dst[key]=v;
                }
            }
            for(const key of Object.keys(defaults))
                if(typeof defaults[key]==='boolean' && typeof saved[key]==='boolean')o[key]=saved[key];
            readRanges(saved,o,ranges);
            for(const [key,values] of Object.entries(choices))if(values.includes(saved[key]))o[key]=saved[key];
            const mag=saved.survey||{};
            for(const key of ['reading','profile','curtain','surface','map','contours','reverse','zero','fill'])
                if(typeof mag[key]==='boolean')prefs[key]=mag[key];
            readRanges(mag,prefs,{offset:[0,12],gain:[.1,3],radius:[1,12],interval:[1,25],opacity:[.05,1]});
            if([-1,0,10,30,60].includes(mag.window))prefs.window=mag.window;
            if(['fixed','auto','p95'].includes(mag.scale))prefs.scale=mag.scale;
            if(saved.magColors===1 && Object.hasOwn(global.MagTwinCharts.palettes,mag.palette))
                prefs.palette=mag.palette;
            for(const key of ['simulation','scalar','vector','scalar-itl','scalar-amc','vector-itl','vector-amc']){
                const channel=saved.channels?.[key];
                if(typeof channel==='string' && /^(?:[abd][xyz]?|itl|amc|[ab]Residual)$/.test(channel))
                    selectedChannels[key]=channel;
            }
        }
        const durations=[15,30,60,100];
        try { restore(JSON.parse(localStorage.getItem(storageKey))); } catch (_) { /* private profile */ }
        const scope=global.MagTwinSignal.scope(el,map);
        el('signalToggle').onclick=()=>set('signalSmall',!o.signalSmall);
        el('signalSeconds').onclick=()=>set('signalSeconds',durations[(durations.indexOf(o.signalSeconds)+1)%durations.length]);
        const survey=()=>api.survey();
        function save() {
            const data=JSON.stringify({...o,magColors:1,survey:prefs,channels:selectedChannels});
            try { localStorage.setItem(storageKey,data); } catch (_) { /* Qt persists private profiles */ }
            console.log('MAGTWIN_DISPLAY:'+data);
        }
        function restoreDisplay(data) {
            try { restore(JSON.parse(data)); } catch (_) { return; }
            changeSurvey();
        }
        const syncMenus=installMenus();
        const bindings=[];
        let comparePin=null;
        const targetMenu=el('compareTarget');
        function selectReference(){
            const demo=api.simulation();
            comparePin=demo?.target??null;
            targetMenu.textContent='';
            for(const pin of demo?.targets||[]){
                const option=document.createElement('option');
                option.textContent=pin.userData.label;
                option.value=String(pin.userData.entry.id);
                targetMenu.appendChild(option);
            }
            if(comparePin)targetMenu.value=String(comparePin.userData.entry.id);
        }
        targetMenu.onchange=()=>{
            comparePin=api.simulation()?.targets?.find(pin=>String(pin.userData.entry.id)===targetMenu.value);
            refresh();
        };
        function compareReadout(item){
            const result=item?.comparison;
            const show=o.mcJre && o.trackCompare && o.trackReadout && o.style!=='natural' && !!comparePin;
            el('datum').hidden=show;
            el('compareLegend').hidden=!show;
            el('trackErrors').hidden=!show || !result;
            if(!show)return;
            const write=(id,text)=>{const field=el(id);if(field.textContent!==text)field.textContent=text;};
            write('truthLabel','真值 '+comparePin.userData.label);
            if(!result)return;
            el('lastEstimate').hidden=!item.expired;
            const error=value=>value>0 && value<.01?'<0.01':value.toFixed(2);
            write('positionError',error(result.position)+' m');
            el('speedErrorRow').hidden=result.velocity===null;
            if(result.velocity!==null)write('speedError',error(result.velocity)+' m/s');
        }
        function set(key,value,mag) {
            if(mag) {
                if(key==='channel')selectedChannels[system(survey())]=value;
                else prefs[key]=value;
                survey().configure({[key]:value});
            } else {
                if(key==='style'||key==='target')map.close();
                o[key]=value;
            }
            save();
            refresh();
        }
        function refresh() {
            for(const update of bindings) update();
            el('detectorMethod').hidden=!o.detectorEnabled;
            el('thresholdOptions').hidden=!o.detectorEnabled || o.detector==='obf';
            el('trackOptions').hidden=el('trackLayers').hidden=!o.mcJre;
            el('trackCompareRow').hidden=!comparePin;
            el('trackReadoutRow').hidden=!comparePin || !o.trackCompare;
            el('compareTargetRow').hidden=!o.trackCompare || !(api.simulation()?.targets?.length>1);
            el('obfOptions').hidden=!o.mcJre && (!o.detectorEnabled || o.detector!=='obf');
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
            el('channelMode').textContent=api.simulation()?'矢量 · NED':vector?'矢量 · 原始轴':'标量通道';
            const channel=selectedChannels[system(s)]??(s.channels.itl?'itl':s.channels.amc?'amc':'d');
            if(s.options.channel!==channel)s.configure({channel});
            input.value=s.options.channel;
            syncMenus();
        }
        function changeSurvey() {
            lastSurvey=survey();
            lastSurvey.configure(api.simulation()?{...prefs,window:prefs.window??0}:prefs);
            channelList=null;
            syncChannels(lastSurvey);
            map.reset();
            selectReference();
            compareReadout(null);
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
        checks('flightOptions',{attitude:'姿态仪',flightTapes:'速度与高度',aircraft:'机体',track:'实际航迹',route:'规划航线',waypoints:'航点',home:'返航点',sensors:'探头中心',
            pad:'起飞台',projection:'投影线',centerMap:'局部图跟随'});
        checks('magOptions',{reading:'实时标注',profile:'磁场曲线',curtain:'三维幕帘',surface:'海面测线',map:'磁图',contours:'等值线',
            zero:'去基线',fill:'线间插值'},true);
        checks('paletteOptions',{reverse:'色图反转'},true);
        // Labels and projections belong to the viewport, not the survey data.
        checks('fusionOptions',{peaks:'检测点',candidateLayer:'YOLO 点',photoLayer:'照片叠加',objects:'点位编号'});
        checks('magOptions',{legend:'色棒',signal:'信号窗'});
        checks('diagnostics',{stats:'性能统计'});
        checks('seaOptions',{water:'动态海面',reflection:'水面反光',grid:'参考网格',floor:'海底 −120 m',chart:'本地边界'});
        checks('demoOptions',{target:'仿真目标'});
        ranges('magRanges',[['offset','偏移 m',0,12,.2],['gain','振幅倍率',.1,3,.1],
            ['radius','线旁邻域 m',1,12,1],['interval','等值间隔',1,25,1],['opacity','磁图透明度',.05,1,.05]],true);
        ranges('tailOptions',[['tailAngle','机尾俯角 °',12,42,1]]);
        bind(el('detectorEnabled'),'detectorEnabled',false);
        bind(el('detector'),'detector',false);
        bind(el('mcJre'),'mcJre',false);
        bind(el('trackProbe'),'trackProbe',false);
        bind(el('trackEllipse'),'trackEllipse',false);
        bind(el('trackCompare'),'trackCompare',false);
        bind(el('trackReadout'),'trackReadout',false);
        ranges('thresholdOptions',[['threshold','阈值 nT',1,100,1]]);
        ranges('obfOptions',[['obfScale','尺度 m',3,40,1],['obfMin','RMS nT',.5,20,.5]]);
        ranges('seaRanges',[['fog','海雾',0,2,.1],['wave','浪幅 m',0,.55,.01],['opacity','水面不透明度',0,1,.05]]);
        const simulation=global.MagTwinPlan.editor(T,el,api.runSimulation,map.configureTarget);
        el('setupSimulation').onclick=el('editSimulation').onclick=()=>{
            const marine=api.simulation();
            if(!marine)return;
            open(false);
            simulation.open(marine.plan);
        };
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
            if((packet.simToken||0)!==(api.simulation()?.token||0))return;
            if((packet.replayToken||0)!==(api.player()?.token||0))return;
            map.setEvidence(packet);
            const list=el('yoloList');
            list.textContent='';
            const points=map.candidates();
            list.hidden=!points.length;
            points.forEach((point,i)=>{
                const row=document.createElement('button');
                row.textContent=point.label+'   '+point.lat.toFixed(6)+'°   '+point.lon.toFixed(6)+'°';
                row.onclick=()=>{
                    open(false);
                    if(o.style==='natural')set('style','clear',false);
                    if(!o.candidateLayer)set('candidateLayer',true,false);
                    map.focusEvidence(true,i);
                    row.blur?.();
                };
                list.appendChild(row);
            });
            const count=map.count();
            el('fusionSummary').textContent=[packet.corrected,packet.image?'已同步叠加图':'',
                count?count+' 个候选点':''].filter(Boolean).join(' · ');
            el('fusionActions').hidden=!map.hasEvidence();
            el('locateFusion').disabled=!map.hasEvidence();
            el('nextCandidate').disabled=!count;
        }
        let nextReplayToken=0,readId=0;
        function stageReplay(token){nextReplayToken=token;}
        for(const id of ['file','geojson'])el(id).onchange=async event=>{
            const input=event.target, file=input.files[0];
            if(!file)return;
            const token=nextReplayToken, currentRead=id==='file'?++readId:0;
            if(id==='file')nextReplayToken=0;
            try {
                if(file.size> (id==='file'?40000000:5000000)) throw Error('文件过大，请分区或分段导入');
                const text=await file.text();
                if(id==='file'){
                    if(currentRead!==readId)return;
                    const hz=el('replayHz');
                    if(hz.validity && !hz.validity.valid)throw Error('采样率范围 1–500 Hz');
                    api.replay({...global.MagTwinReplay.parse(text,el('clockType').value==='seconds',Number(hz.value||0)),file:file.name,token});
                }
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
                if(!el('review').hidden){map.close();return;}
                simulation.close();
                el('runChoice').hidden=true;
                open(false);
            }
            if(!el('simulation').hidden || event.target?.matches?.('input, select'))return;
            if(event.key==='Home')api.camera('follow');
        });
        let dockWidth=0, dockHeight=0;
        function viewport(v){
            dockWidth=v.dockWidth||0;
            dockHeight=v.dockHeight||0;
            document.documentElement.style.setProperty('--top',Math.max(52,v.top+3)+'px');
        }
        let recorder=null, detection={available:false}, activeReplay=0,wasEnded=false;
        function setDetection(update) {
            if((update.simToken||0)!==(api.simulation()?.token||0))return;
            detection=update;
            refreshRecorder();
        }
        el('detectRun').onclick=e=>{
            if(!e.isTrusted || el('detectRun').hidden || detection.busy || recorder?.active)return;
            if(o.style==='natural')set('style','clear',false);
            if(!o.candidateLayer)set('candidateLayer',true,false);
            const replay=api.player();
            if(replay && !replay.ended)return;
            const demo=api.simulation();
            if(demo && (!demo.ended || detection.simToken!==demo.token))return;
            console.info('MAGTWIN_DETECT:'+(demo?-demo.token:(replay?.token||0)));
        };
        el('simEnd').onclick=()=>{api.simulation()?.finish();refreshRecorder();};
        el('simAgain').onclick=()=>{
            const demo=api.simulation();
            if(demo?.ended)api.runSimulation({...demo.plan,recordData:demo.autoSave});
        };
        el('simSave').onclick=e=>{
            const demo=api.simulation();
            if(e.isTrusted && demo?.ended && !el('simSave').disabled)
                console.info('MAGTWIN_SIM:'+demo.token+':save:');
        };
        function refreshRecorder() {
            const button=el('capture');
            button.hidden=!recorder || el('sceneMode').value!=='marine';
            if(button.hidden || recorder.active || !recorder.listening)el('runChoice').hidden=true;
            const detect=el('detectRun');
            const replay=api.player();
            const demo=api.simulation(), end=!!demo?.ended;
            const same=(detection.simToken||0)===(demo?.token||0) && (detection.token||0)===(replay?.token||0);
            const ready=demo?end:replay?replay.ended && !!replay.token:!button.hidden;
            el('simEnd').hidden=!demo || end;
            el('simEnd').textContent=demo?.autoSave?'结束并保存':'结束仿真';
            el('simAgain').hidden=!end;
            const save=el('simSave');
            save.hidden=!end || (same && detection.trashed);
            save.disabled=!same || !detection.complete || detection.busy || detection.saved;
            save.textContent=!same?'整理中…':detection.saved?'已保存':detection.saveError?'保存失败':!detection.complete?'整理中…':'保存';
            save.title=detection.saveError||detection.file||'保存仿真数据';
            save.classList.toggle('error',!!detection.saveError);
            detect.hidden=el('yoloMenu').hidden=!ready || !!recorder?.active || !same || detection.trashed || (!demo && !detection.available);
            detect.disabled=!!detection.busy || !detection.available;
            detect.textContent=detection.busy?'检测中…':detection.error?'重试 YOLO':
                detection.count>=0?'YOLO · '+detection.count:'YOLO';
            detect.title=detection.error||(!detection.available && demo?'需要完整记录和 LibTorch':'检测本次磁图');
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
            const token=api.player()?.token||0;
            if(activeReplay!==token){
                activeReplay=token;
                setEvidence({replayToken:token});
                console.log('MAGTWIN_REPLAY:'+token);
            }
            wasEnded=false;
            if(api.simulation())setEvidence({simToken:api.simulation().token});
            refreshRecorder();
            el('demo').disabled=connected;
            el('file').disabled=connected;
            el('record').hidden=name!=='replay';
            el('playback').hidden=name!=='replay';
            simulation.close();
            el('objectsPanel').hidden=el('setupSimulation').hidden=name!=='demo';
            el('inspectSource').disabled=!api.simulation()?.target;
            el('datum').textContent=name==='demo'?'海域仿真':'海平面 0 m · 非实测海图';
            el('tools').hidden=el('mini').hidden=false;
            changeSurvey();
        }
        function draw(state){
            const s=state.survey,p=s.latest;
            const stale=!p || state.ms-p.ms>2000;
            const now=performance.now();
            if(!el('simulation').hidden && el('review').hidden)simulation.tick(now);
            const frameMs=now-prior;
            prior=now;
            ++frames;
            if(o.stats){interval.push(frameMs);maxFrame=Math.max(maxFrame,frameMs);}
            if(s!==lastSurvey)changeSurvey();
            syncChannels(s);
            state.stale=stale;
            state.settings={...o,map:s.options.map,reading:s.options.reading};
            state.unit='nT';
            state.dockWidth=dockWidth;
            state.dockHeight=dockHeight;
            state.comparePin=comparePin;
            map.draw(state);
            if('tracked' in state)compareReadout(state.tracked);
            if(now-lastInfo<50 && lastSource===state.source)return;
            el('tailOptions').hidden=state.source!=='LIVE';
            scope.draw(state);
            lastInfo=now;
            lastSource=state.source;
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
            if(state.demo && wasEnded!==state.demo.ended){
                wasEnded=state.demo.ended;
                refreshRecorder();
            }
            if(player?.skipped)el('quality').textContent+=' · 跳过 '+player.skipped+' 行';
            if(player){
                if(wasEnded!==player.ended){wasEnded=player.ended;refreshRecorder();}
                el('pause').textContent=player.playing?'暂停':'播放';
                el('seek').max=player.duration;
                el('seek').value=player.time;
                el('elapsed').textContent=(player.time/1000).toFixed(1)+' s · '+player.hz+' Hz';
            }
            const n=Math.min(50,s.history.length);
            const span=n>1?p.ms-s.history.at(-n).ms:0;
            const rate=span>0?(n-1)*1000/span:null;
            console.log('MAGTWIN_HUD:'+JSON.stringify({...state.frame,source:state.source,
                attitudeVisible:o.attitude,flightTapesVisible:o.flightTapes,modeBounds:modeBounds(),
                reviewOpen:!el('review').hidden || !el('simulation').hidden,panelOpen:!drawer.hidden || !el('review').hidden || !el('simulation').hidden,rate:stale?null:rate,mag:stale?quality:(p.vector?'VEC':'S1/S2'),valid:!!state.subject}));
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
        return {o,draw,viewport,mode,map,restoreDisplay,stageReplay,setDetection,setSurveySettings,setEvidence,detect:()=>set('style','clear',false),close:()=>open(false)};
    }
    global.MagTwinScene={create};
})(window);
