import QtQuick

// Plot only. Display resets do not alter the acquisition or compensation data.
Canvas {
    id: plot
    property var series: []
    property var times: []
    // Optional source sample positions for min/max decimated history.
    property var indices: []
    onIndicesChanged: if (visible) requestPaint()
    property bool epochMs: false
    property string emptyText: ""
    property bool cleared: false
    onSeriesChanged: if (visible) requestPaint()
    onTimesChanged: if (visible) requestPaint()
    onWidthChanged: if (visible) requestPaint()
    onHeightChanged: if (visible) requestPaint()
    onClearedChanged: if (visible) requestPaint()
    onEmptyTextChanged: if (visible) requestPaint()
    onVisibleChanged: if (visible) requestPaint()

    function clockSeconds(raw) {
        if (raw === undefined || raw === null) return NaN
        // Plot epoch samples numerically. Only the handful of visible ticks need local time.
        if (epochMs) return Number(raw) / 1000
        const text = String(raw).trim()
        const clock = text.match(/^(?:\d{4}[-/]\d\d[-/]\d\d[ T])?(\d{1,2}):(\d\d):(\d\d(?:\.\d+)?)$/)
        if (!clock && !/^\d{1,6}(?:\.\d+)?$/.test(text)) return NaN
        const value = Number(text)
        const h = clock ? Number(clock[1]) : Math.floor(value/10000)
        const m = clock ? Number(clock[2]) : Math.floor(value/100)%100
        const s = clock ? Number(clock[3]) : value%100
        return h < 24 && m < 60 && s < 60 ? h*3600+m*60+s : NaN
    }

    function label(seconds) {
        if (epochMs) {
            const date = new Date(Math.round(seconds * 1000))
            return [date.getHours(), date.getMinutes(), date.getSeconds()]
                .map(v => String(v).padStart(2,"0")).join("")
        }
        const sec = Math.floor(seconds) % 86400
        return [Math.floor(sec/3600), Math.floor(sec/60)%60, sec%60]
            .map(v => String(v).padStart(2,"0")).join("")
    }

    onPaint: {
        if (!visible) return
        const ctx = getContext("2d")
        const w = width, h = height
        ctx.clearRect(0,0,w,h)
        const left = 74, right = 27, top = 10, bottom = 26
        const pw = w - left - right, ph = h - top - bottom
        if (pw < 12 || ph < 16) return
        const data = cleared ? [] : series
        let lo = Infinity, hi = -Infinity, count = 0
        for (const line of data) {
            count = Math.max(count,line.values.length)
            for (const v of line.values) {
                if (!Number.isFinite(v)) continue
                lo = Math.min(lo, v)
                hi = Math.max(hi, v)
            }
        }
        const valid = count > 1 && Number.isFinite(lo)
        const indexed = valid && indices.length === count && indices[count-1] > 0
        const precision = indexed && hi > lo ? Math.min(7, Math.max(2, 1 - Math.floor(Math.log10(hi-lo)))) : 2
        const margin = Math.max(Math.pow(10, 1-precision),(hi-lo)*.1)
        hi += margin
        lo -= margin
        ctx.lineWidth = 1
        ctx.strokeStyle = "#E4ECF2"
        ctx.fillStyle = "#405B72"
        ctx.textAlign = "right"
        ctx.font = "14px 'Times New Roman', serif"
        const ny = ph > 140 ? 4 : 3
        for (let i=0; i<=ny; ++i) {
            const y = top + ph*i/ny
            ctx.beginPath(); ctx.moveTo(left,y); ctx.lineTo(left+pw,y); ctx.stroke()
            const value = hi-(hi-lo)*i/ny
            if (valid) ctx.fillText((Math.abs(value)<0.5*Math.pow(10,-precision) ? 0 : value).toFixed(precision),left-9,y+4)
        }

        // Unwrap midnight. Repeated coarse timestamps retain the sample spacing.
        const seconds = []
        let day = 0, ordered = valid && times.length === count
        for (let i=0; i<count; ++i) {
            let t = clockSeconds(times[i]) + day
            if (!epochMs && i && t < seconds[i-1]-43200) { day += 86400; t += 86400 }
            if (!Number.isFinite(t) || (i && t <= seconds[i-1])) ordered = false
            seconds.push(t)
        }
        const span = seconds[count-1]-seconds[0]
        const lastIndex = indexed ? indices[count-1] : count-1
        let sample = 0
        const nx = Math.max(1, Math.min(6, Math.floor(pw/82)))
        ctx.textAlign = "center"
        let previous = ""
        for (let i=0; i<=nx; ++i) {
            const x = left + pw*i/nx
            ctx.beginPath(); ctx.moveTo(x,top); ctx.lineTo(x,top+ph); ctx.stroke()
            const tick = lastIndex*i/nx
            if (indexed) {
                while (sample < count-1 && indices[sample+1] <= tick) ++sample
            }
            const t = indexed ? seconds[sample] : ordered ? seconds[0]+span*i/nx : seconds[Math.round(tick)]
            if (!valid || !Number.isFinite(t)) continue
            const stamp = label(t)
            if (stamp !== previous) ctx.fillText(stamp,x,h-6)
            previous = stamp
        }
        if (!valid) {
            if (!cleared && emptyText.length) {
                ctx.font = "14px sans-serif"
                ctx.fillText(emptyText,w/2,h/2)
            }
            return
        }
        for (const line of data) {
            ctx.strokeStyle = line.color
            ctx.lineWidth = 1.65
            ctx.lineJoin = "round"
            ctx.beginPath()
            let connected = false
            for (let i=0; i<line.values.length; ++i) {
                const v = line.values[i]
                if (!Number.isFinite(v)) { connected=false; continue }
                const x = left + pw*(indexed ? indices[i]/lastIndex : ordered ? (seconds[i]-seconds[0])/span : i/(count-1))
                const y = top + ph*(hi-v)/(hi-lo)
                if (connected) ctx.lineTo(x,y)
                else ctx.moveTo(x,y)
                connected = true
            }
            ctx.stroke()
        }
    }
}
