import AppKit
import AVFoundation
import CoreAudio
import CoreImage
import IOKit.ps
import IOKit.pwr_mgt
import Network

// Wecker --test [--mute] [--window] [--autoend N]
let args = CommandLine.arguments
let testMode = args.contains("--test")
let mute = args.contains("--mute")
let windowed = args.contains("--window")
let autoEnd: Double? = testMode ? args.firstIndex(of: "--autoend").flatMap { $0 + 1 < args.count ? Double(args[$0 + 1]) : nil } : nil
let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Wecker")
try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

func log(_ s: String) { FileHandle.standardError.write("\(Date()) \(s)\n".data(using: .utf8)!) }

struct Config: Codable { var time = "06:30"; var days = [1, 2, 3, 4, 5]; var vorlauf: Int? = nil; var name: String? = nil; var port: Int? = nil; var aufgabe: String? = nil } // 1 = Montag; vorlauf = stille Scan-Minuten vor dem Alarm; name = für die Begrüßung; port = fester Port für die iPad-Station (Standard 8737); aufgabe = "qr", "text" oder "beide"
struct State: Codable { var day = ""; var started = false; var stopped = false }
func loadJSON<T: Codable>(_ f: String, _ d: T) -> T {
    guard let x = try? Data(contentsOf: dir.appendingPathComponent(f)) else { return d }
    do { return try JSONDecoder().decode(T.self, from: x) } catch { log("\(f) ungültig, nutze Standard"); return d }
}
func saveState(_ s: State) { try? JSONEncoder().encode(s).write(to: dir.appendingPathComponent("state.json"), options: .atomic) }
func alarmDate(_ c: Config, _ now: Date) -> Date {
    let p = c.time.split(separator: ":").compactMap { Int($0) }
    let ok = p.count == 2 && (0..<24).contains(p[0]) && (0..<60).contains(p[1])
    return Calendar.current.date(bySettingHour: ok ? p[0] : 6, minute: ok ? p[1] : 30, second: 0, of: now)!
}
func dayKey(_ d: Date) -> String {
    let c = Calendar.current.dateComponents([.year, .month, .day], from: d)
    return "\(c.year!)-\(c.month!)-\(c.day!)"
}
func isoDay(_ d: Date) -> Int { (Calendar.current.component(.weekday, from: d) + 5) % 7 + 1 }

func localIP() -> String? {
    var head: UnsafeMutablePointer<ifaddrs>?
    guard getifaddrs(&head) == 0 else { return nil }
    defer { freeifaddrs(head) }
    var found: [String: String] = [:]
    var p = head
    while let i = p {
        defer { p = i.pointee.ifa_next }
        guard let a = i.pointee.ifa_addr, a.pointee.sa_family == UInt8(AF_INET) else { continue }
        let n = String(cString: i.pointee.ifa_name)
        guard n.hasPrefix("en") else { continue }
        var h = [CChar](repeating: 0, count: Int(NI_MAXHOST))
        getnameinfo(a, socklen_t(a.pointee.sa_len), &h, socklen_t(h.count), nil, 0, NI_NUMERICHOST)
        let s = String(cString: h)
        if !s.hasPrefix("169.254") { found[n] = s }
    }
    return found["en0"] ?? found.sorted { $0.key < $1.key }.first?.value
}

// MARK: iPad-Station: geheimer Schlüssel in der Adresse, damit nur die Station den QR-Code abrufen kann
let stationKey: String = {
    let f = dir.appendingPathComponent("station-key")
    if let s = try? String(contentsOf: f, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines), s.count >= 8 { return s }
    let s = (0..<6).map { _ in String(format: "%02x", UInt8.random(in: 0...255)) }.joined()
    try? s.write(to: f, atomically: true, encoding: .utf8)
    return s
}()
func stationPort() -> UInt16 { UInt16(clamping: loadJSON("config.json", Config()).port ?? 8737) }
if args.contains("--station-url") {
    print("http://\(localIP() ?? "<IP-des-Macs>"):\(stationPort())/k/\(stationKey)")
    exit(0)
}
// MARK: Spruch abtippen
// aufgabe "qr": nur scannen; "text": Spruch am Mac oder an der iPad-Station abtippen; "beide": scannen, dann am Handy abtippen
func aufgabe() -> String {
    let a = (loadJSON("config.json", Config()).aufgabe ?? "qr").lowercased()
    return ["qr", "text", "beide"].contains(a) ? a : "qr"
}
func sprueche() -> [String] { // eigene Liste neben der config.json, sonst die mitgelieferte
    let files = [dir.appendingPathComponent("sprueche.txt"), Bundle.main.url(forResource: "sprueche", withExtension: "txt")].compactMap { $0 }
    for f in files {
        guard let t = try? String(contentsOf: f, encoding: .utf8) else { continue }
        let l = t.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty && !$0.hasPrefix("#") }
        if !l.isEmpty { return l }
    }
    return ["Ich stehe jetzt auf, weil mein Tag mir gehört."]
}
// Tippfehler zählen, Autokorrektur nicht: typografische Zeichen und Leerraum vereinheitlichen
func normal(_ s: String) -> [Character] {
    var t = s.precomposedStringWithCanonicalMapping
    for (a, b) in [("’‘‚`´", "'"), ("„“”«»", "\""), ("–—", "-"), ("…", "...")] { for ch in a { t = t.replacingOccurrences(of: String(ch), with: b) } }
    return Array(t.split(whereSeparator: { $0.isWhitespace }).joined(separator: " "))
}
func spruchOK(_ soll: String, _ ist: String) -> Bool { !soll.isEmpty && normal(soll) == normal(ist) }
func fehlerText(_ soll: String, _ ist: String) -> String {
    let a = normal(soll), b = normal(ist)
    var n = 0; while n < min(a.count, b.count) && a[n] == b[n] { n += 1 }
    return n > 0 ? "Noch nicht ganz. Die ersten \(n) Zeichen stimmen." : "Noch nicht ganz. Schon der Anfang weicht ab."
}
func esc(_ s: String) -> String {
    s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
}
// Seite fürs Handy nach dem Scan (aufgabe "beide")
func spruchSeite(_ spruch: String, _ fehler: String, _ bisher: String) -> Data {
    """
    <!doctype html><html lang=de><meta charset=utf-8><meta name=viewport content='width=device-width,initial-scale=1'><title>Wecker</title>
    <style>body{font:20px -apple-system,sans-serif;background:#ffd35c;margin:0;padding:8vh 22px;text-align:center}
    #s{font-size:26px;font-weight:700;line-height:1.35;margin:0 0 26px;user-select:none;-webkit-user-select:none;-webkit-touch-callout:none}
    textarea{font-size:22px;font-family:inherit;width:100%;box-sizing:border-box;padding:14px;border-radius:14px;border:2px solid #000;min-height:5.5em}
    button{font-size:24px;padding:16px 36px;border-radius:16px;border:0;background:#000;color:#fff;margin-top:18px}#f{color:#a01d10;font-weight:700;min-height:1.4em}</style>
    <p>Tippe diesen Satz genau ab:</p><p id=s>\(esc(spruch))</p><p id=f>\(esc(fehler))</p>
    <form method=get><textarea name=t autocomplete=off autocorrect=off autocapitalize=off spellcheck=false autofocus onpaste='return false' ondrop='return false'>\(esc(bisher))</textarea><br><button>Fertig</button></form>
    <script>const t=document.querySelector('textarea');t.addEventListener('keydown',e=>{if(e.key==='Enter'){e.preventDefault();t.form.submit()}})</script>
    """.data(using: .utf8)!
}
func queryItems(_ q: String) -> [String: String] { // Formular schickt Leerzeichen als +
    var r: [String: String] = [:]
    for p in q.split(separator: "&") {
        let kv = p.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
        let dec = { (x: Substring) in x.replacingOccurrences(of: "+", with: " ").removingPercentEncoding ?? "" }
        r[dec(kv[0])] = kv.count > 1 ? dec(kv[1]) : ""
    }
    return r
}

// eigener Sound (sound.m4a/mp3/wav) > Morgenstimmung
func soundURL() -> URL? {
    let own = ["m4a", "mp3", "wav"].map { dir.appendingPathComponent("sound.\($0)") }
    return (own + [Bundle.main.url(forResource: "morgenstimmung", withExtension: "m4a")].compactMap { $0 })
        .first { FileManager.default.fileExists(atPath: $0.path) }
}

// MARK: eingebaute Lautsprecher, unabhängig von Kopfhörern/Bluetooth
func addr(_ s: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
    AudioObjectPropertyAddress(mSelector: s, mScope: scope, mElement: kAudioObjectPropertyElementMain)
}
func builtinSpeaker() -> (AudioDeviceID, String)? {
    var a = addr(kAudioHardwarePropertyDevices), size = UInt32(0)
    let sys = AudioObjectID(kAudioObjectSystemObject)
    guard AudioObjectGetPropertyDataSize(sys, &a, 0, nil, &size) == 0 else { return nil }
    var ids = [AudioDeviceID](repeating: 0, count: Int(size) / 4)
    guard AudioObjectGetPropertyData(sys, &a, 0, nil, &size, &ids) == 0 else { return nil }
    for id in ids {
        var t = UInt32(0), n = UInt32(4), q = addr(kAudioDevicePropertyTransportType)
        AudioObjectGetPropertyData(id, &q, 0, nil, &n, &t)
        var st = addr(kAudioDevicePropertyStreams, kAudioDevicePropertyScopeOutput), ss = UInt32(0)
        AudioObjectGetPropertyDataSize(id, &st, 0, nil, &ss)
        guard t == kAudioDeviceTransportTypeBuiltIn, ss > 0 else { continue }
        var uid: Unmanaged<CFString>?
        var us = UInt32(MemoryLayout<CFString?>.size), u = addr(kAudioDevicePropertyDeviceUID)
        guard AudioObjectGetPropertyData(id, &u, 0, nil, &us, &uid) == 0, let v = uid?.takeRetainedValue() else { continue }
        if (v as String).contains("Speaker") { return (id, v as String) }
    }
    return nil
}
func getVolume(_ id: AudioDeviceID) -> Float? {
    var a = addr(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioDevicePropertyScopeOutput), v = Float32(0), n = UInt32(4)
    return AudioObjectGetPropertyData(id, &a, 0, nil, &n, &v) == 0 ? v : nil
}
func setVolume(_ id: AudioDeviceID, _ vol: Float) {
    var a = addr(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioDevicePropertyScopeOutput), v = Float32(vol)
    AudioObjectSetPropertyData(id, &a, 0, nil, 4, &v)
    var m = addr(kAudioDevicePropertyMute, kAudioDevicePropertyScopeOutput), off = UInt32(0)
    AudioObjectSetPropertyData(id, &m, 0, nil, 4, &off)
}
func makeTone() -> Data {
    let sr = 44100, n = sr * 2
    var pcm = Data()
    for i in 0..<n {
        let t = Double(i) / Double(sr), slot = Int(t / 0.125)
        let on = slot % 2 == 0 && slot < 10
        let f = slot % 4 == 0 ? 880.0 : 1175.0, x = sin(2 * .pi * f * t)
        let local = t.truncatingRemainder(dividingBy: 0.125), env = min(1, min(local, 0.125 - local) / 0.005)
        var s = Int16(on ? tanh(3 * x) * env * 30000 : 0).littleEndian
        pcm.append(Data(bytes: &s, count: 2))
    }
    var d = Data()
    func u32(_ v: Int) { var x = UInt32(v).littleEndian; d.append(Data(bytes: &x, count: 4)) }
    func u16(_ v: Int) { var x = UInt16(v).littleEndian; d.append(Data(bytes: &x, count: 2)) }
    d.append("RIFF".data(using: .ascii)!); u32(36 + pcm.count); d.append("WAVEfmt ".data(using: .ascii)!)
    u32(16); u16(1); u16(1); u32(sr); u32(sr * 2); u16(2); u16(16)
    d.append("data".data(using: .ascii)!); u32(pcm.count); d.append(pcm)
    return d
}
func onAC() -> Bool {
    let i = IOPSCopyPowerSourcesInfo().takeRetainedValue()
    return (IOPSGetProvidingPowerSourceType(i)?.takeUnretainedValue() as String?) == kIOPSACPowerValue
}

// MARK: Sonnenaufgang im Hintergrund, jeden Tag andere Berge
let speed = testMode ? args.firstIndex(of: "--speed").flatMap { $0 + 1 < args.count ? Double(args[$0 + 1]) : nil } ?? 1 : 1
struct RGB { var r, g, b: CGFloat
    func mix(_ o: RGB, _ t: CGFloat) -> RGB { RGB(r: r + (o.r - r) * t, g: g + (o.g - g) * t, b: b + (o.b - b) * t) }
    func ns(_ a: CGFloat = 1) -> NSColor { NSColor(srgbRed: r, green: g, blue: b, alpha: a) }
}
final class Dawn: NSView {
    let start = Date()
    var rng: UInt64
    var ridges: [[(CGFloat, CGFloat, CGFloat)]] = [], stars: [(CGFloat, CGFloat, CGFloat, CGFloat)] = [], motes: [(CGFloat, CGFloat, CGFloat, CGFloat)] = []
    var sunX: CGFloat = 0.7, dayAfter: CGFloat = 180
    func rnd() -> CGFloat { rng = rng &* 6364136223846793005 &+ 1442695040888963407; return CGFloat(rng >> 33) / CGFloat(1 << 31) }
    override init(frame: NSRect) {
        rng = UInt64(abs(dayKey(Date()).hashValue % 1_000_000) + 7)
        if testMode { rng = UInt64.random(in: 1...1_000_000) }
        super.init(frame: frame)
        for _ in 0..<12 { _ = rnd() }
        sunX = 0.25 + 0.5 * rnd()
        ridges = (0..<4).map { _ in (0..<5).map { k in (0.4 / CGFloat(k + 1) * (0.6 + rnd()), CGFloat(k + 1) * (1.2 + 1.6 * rnd()), 6.28 * rnd()) } }
        stars = (0..<220).map { _ in (rnd(), 0.35 + 0.65 * rnd(), 0.4 + 1.4 * rnd(), 6.28 * rnd()) }
        motes = (0..<70).map { _ in (rnd(), rnd(), 0.004 + 0.012 * rnd(), 6.28 * rnd()) }
    }
    required init?(coder: NSCoder) { nil }
    override func draw(_ dirty: NSRect) {
        let t = CGFloat(Date().timeIntervalSince(start) * speed), w = bounds.width, h = bounds.height
        let p = min(1, t / dayAfter) // dann ist es Tag
        let keys: [(CGFloat, RGB, RGB)] = [
            (0, RGB(r: 0.03, g: 0.04, b: 0.13), RGB(r: 0.13, g: 0.11, b: 0.28)),
            (0.35, RGB(r: 0.12, g: 0.12, b: 0.36), RGB(r: 0.86, g: 0.46, b: 0.46)),
            (0.65, RGB(r: 0.28, g: 0.40, b: 0.72), RGB(r: 1.0, g: 0.70, b: 0.45)),
            (1, RGB(r: 0.42, g: 0.66, b: 0.92), RGB(r: 1.0, g: 0.87, b: 0.66))]
        var i = 0; while i < keys.count - 2 && p > keys[i + 1].0 { i += 1 }
        let f = (p - keys[i].0) / (keys[i + 1].0 - keys[i].0)
        let top = keys[i].1.mix(keys[i + 1].1, f), bot = keys[i].2.mix(keys[i + 1].2, f)
        NSGradient(starting: bot.ns(), ending: top.ns())!.draw(in: bounds, angle: 90)
        // Sterne verblassen
        let sa = max(0, 1 - p * 2.2)
        if sa > 0 { for s in stars {
            let a = sa * (0.55 + 0.45 * sin(t * 0.9 + s.3))
            NSColor(white: 1, alpha: a).setFill()
            NSBezierPath(ovalIn: NSRect(x: s.0 * w, y: s.1 * h, width: s.2, height: s.2)).fill()
        } }
        // Sonne mit Glühen
        let sy = h * (-0.08 + 0.55 * min(1, p * 1.1)), sc = NSPoint(x: w * sunX, y: sy)
        let warm = RGB(r: 1, g: 0.55, b: 0.3).mix(RGB(r: 1, g: 0.96, b: 0.82), p)
        NSGradient(colors: [warm.ns(0.55 * min(1, p * 3)), warm.ns(0)])!.draw(fromCenter: sc, radius: 0, toCenter: sc, radius: h * 0.6, options: [])
        NSGradient(colors: [RGB(r: 1, g: 0.98, b: 0.9).ns(), warm.ns()])!.draw(fromCenter: sc, radius: 0, toCenter: sc, radius: h * 0.06, options: [])
        // Bergketten mit Dunst, langsam ziehend
        let night = RGB(r: 0.05, g: 0.05, b: 0.12), day = RGB(r: 0.16, g: 0.30, b: 0.32)
        for (li, rd) in ridges.enumerated() {
            let depth = CGFloat(li) / 3, base = h * (0.40 - 0.09 * CGFloat(li)), amp = h * (0.10 + 0.03 * CGFloat(li))
            let col = night.mix(day, p).mix(bot, 0.65 * (1 - depth))
            let drift = t * (1.5 + 5 * CGFloat(li))
            let path = NSBezierPath(); path.move(to: NSPoint(x: 0, y: 0))
            var x: CGFloat = 0
            while x <= w + 8 {
                let u = (x + drift) / w
                let y = base + amp * rd.reduce(0) { $0 + $1.0 * sin(u * $1.1 * 6.28 + $1.2) }
                path.line(to: NSPoint(x: x, y: y)); x += 8
            }
            path.line(to: NSPoint(x: w, y: 0)); path.close()
            col.ns().setFill(); path.fill()
            if li < 3 { NSGradient(colors: [bot.ns(0.25 * (1 - depth)), bot.ns(0)])!.draw(in: NSRect(x: 0, y: 0, width: w, height: base), angle: 90) }
        }
        // aufsteigende Lichtpunkte
        for m in motes {
            let y = (m.1 + t * m.2).truncatingRemainder(dividingBy: 1) * h * 0.7
            let x = m.0 * w + 18 * sin(t * 0.3 + m.3), a = 0.35 * (0.5 + 0.5 * sin(t * 1.3 + m.3)) * sin(.pi * y / (h * 0.7))
            RGB(r: 1, g: 0.85, b: 0.6).ns(a).setFill()
            NSBezierPath(ovalIn: NSRect(x: x, y: y, width: 4, height: 4)).fill()
        }
    }
}

// MARK: Stations-Seite fürs iPad: zeigt Uhr und QR-Code, klingelt mit
let stationHTML = #"""
<!doctype html><html lang=de><meta charset=utf-8>
<meta name=viewport content="width=device-width,initial-scale=1,user-scalable=no">
<meta name=apple-mobile-web-app-capable content=yes><title>Wecker</title>
<style>
html,body{margin:0;height:100%;font-family:-apple-system,sans-serif;background:#0b1030;color:#fff;transition:background 2s,color 2s}
body.ring{background:#ffd35c;color:#000}body.silent{background:#f6e7c8;color:#000}
#w{display:flex;flex-direction:column;align-items:center;justify-content:center;height:100%;text-align:center;gap:28px}
#clock{font-size:110px;font-weight:700;font-variant-numeric:tabular-nums}
#qr{width:min(70vw,55vh);image-rendering:pixelated;background:#fff;padding:18px;border-radius:28px;display:none}
#hint{font-size:26px;max-width:85vw;line-height:1.35}
button{font-size:30px;padding:22px 44px;border-radius:22px;border:0;background:#ffd35c}
#spruch{font-size:34px;font-weight:700;max-width:85vw;line-height:1.3;display:none;user-select:none;-webkit-user-select:none}
#tipp{font-size:26px;font-family:inherit;padding:14px;width:min(85vw,760px);min-height:3.2em;border-radius:16px;border:2px solid #000;display:none}
#fehler{font-size:22px;color:#a01d10;font-weight:700;min-height:1.3em}
</style>
<div id=w><div id=clock></div><img id=qr alt=""><div id=hint>Einmal antippen, damit das iPad klingeln darf.</div>
<div id=spruch></div><textarea id=tipp placeholder="Hier abtippen, dann Enter" autocomplete=off autocorrect=off autocapitalize=off spellcheck=false></textarea><div id=fehler></div>
<button id=go>Station starten</button></div>
<script>
const K='/k/%KEY%',$=i=>document.getElementById(i);
let ctx,buf,src,url='',last='',greetUntil=0;
async function wake(){try{await navigator.wakeLock.request('screen')}catch(e){}}
$('go').onclick=async()=>{
  ctx=new(window.AudioContext||window.webkitAudioContext)();await ctx.resume();
  try{const r=await fetch(K+'/sound');buf=await ctx.decodeAudioData(await r.arrayBuffer())}catch(e){}
  $('go').remove();wake();poll()};
document.addEventListener('visibilitychange',()=>{if(document.visibilityState==='visible'){wake();if(ctx)ctx.resume()}});
function play(on){
  if(on&&!src&&ctx&&buf){src=ctx.createBufferSource();src.buffer=buf;src.loop=true;src.connect(ctx.destination);ctx.resume();src.start()}
  if(!on&&src){src.stop();src=null}}
$('tipp').addEventListener('paste',e=>e.preventDefault());$('tipp').addEventListener('drop',e=>e.preventDefault());
$('tipp').addEventListener('keydown',async e=>{if(e.key!=='Enter')return;e.preventDefault();
  try{const j=await(await fetch(K+'/tippen?t='+encodeURIComponent($('tipp').value),{cache:'no-store'})).json();
    $('fehler').textContent=j.ok?'':j.fehler}catch(x){$('fehler').textContent='Keine Verbindung zum Mac …'}});
let spruch='';
async function poll(){
  try{
    const j=await(await fetch(K+'/status',{cache:'no-store'})).json();
    if(j.u!==url){url=j.u;if(url)$('qr').src=K+'/qr.png?'+Date.now()}
    $('qr').style.display=url?'block':'none';
    document.body.className=j.s;
    if(j.s==='idle'&&(last==='ring'||last==='silent'))greetUntil=Date.now()+15*60e3;
    $('hint').textContent=
      j.s==='ring'?'Mit dem iPhone den Code scannen, dann ist Ruhe.':
      j.s==='silent'?'Jetzt scannen, dann bleibt es still. Sonst klingelt es um '+j.until+'.':
      Date.now()<greetUntil?'Guten Morgen'+(j.name?', '+j.name:'')+'! ☀️':'';
    if(j.s!=='idle'&&j.a==='beide')$('hint').textContent=j.s==='ring'?'Mit dem iPhone den Code scannen und dort den Spruch abtippen, dann ist Ruhe.':
      'Jetzt scannen und den Spruch abtippen, dann bleibt es still. Sonst klingelt es um '+j.until+'.';
    const tippen=j.s!=='idle'&&!!j.t; // Aufgabe "text": hier oder am Mac abtippen
    if(tippen)$('hint').textContent=j.s==='silent'?'Tippe diesen Satz genau ab, dann bleibt es still. Sonst klingelt es um '+j.until+'.':'Tippe diesen Satz genau ab und drücke Enter:';
    if(j.t!==spruch){spruch=j.t;$('tipp').value='';$('fehler').textContent=''}
    $('spruch').textContent=tippen?j.t:'';
    $('spruch').style.display=$('tipp').style.display=tippen?'block':'none';
    if(!tippen)$('fehler').textContent='';
    if(!buf&&j.s==='ring')$('hint').textContent+=' (Ton fehlt, Seite neu laden)';
    play(j.s==='ring');last=j.s;
  }catch(e){$('hint').textContent='Keine Verbindung zum Mac …'}
  setTimeout(poll,1500)}
function clock(){$('clock').textContent=new Date().toLocaleTimeString('de-DE',{hour:'2-digit',minute:'2-digit'})}
clock();setInterval(clock,1000);
</script>
"""#

final class AlarmWindow: NSWindow { override var canBecomeKey: Bool { true } }

final class App: NSObject, NSApplicationDelegate {
    var ringing = false, startAt = Date(), token = "", shownURL = "", noNetSince: Date?
    var listener: NWListener?, player: AVAudioPlayer?, speakerID: AudioDeviceID?, oldVolume: Float?
    var window: NSWindow?, frameTimer: Timer?
    let qr = NSImageView(), title = NSTextField(labelWithString: ""), hint = NSTextField(labelWithString: ""), field = NSTextField()
    let spruchLabel = NSTextField(wrappingLabelWithString: ""), tipp = NSTextField(), fehler = NSTextField(labelWithString: "")
    var spruch = "", task = "qr" // aktueller Spruch und Aufgabe dieses Alarms
    var silentUntil: Date?, lastTick = Date() // silentUntil: stille Scan-Phase bis zum Alarm
    var sleepAssertion: IOPMAssertionID = 0, activity: NSObjectProtocol?

    func applicationDidFinishLaunching(_ n: Notification) {
        activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiatedAllowingIdleSystemSleep, .latencyCritical], reason: "Wecker")
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common)
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in self?.tick() }
        startServer(); log("bereit")
        if testMode { start() } else { tick() }
        if let s = autoEnd { DispatchQueue.main.asyncAfter(deadline: .now() + s) { self.stop("Auto-Ende") } }
    }
    func applicationShouldTerminate(_ s: NSApplication) -> NSApplication.TerminateReply { ringing && !testMode ? .terminateCancel : .terminateNow }

    func hold(_ on: Bool) {
        if on && sleepAssertion == 0 {
            IOPMAssertionCreateWithName(kIOPMAssertPreventUserIdleSystemSleep as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn), "Wecker" as CFString, &sleepAssertion)
        } else if !on && sleepAssertion != 0 { IOPMAssertionRelease(sleepAssertion); sleepAssertion = 0 }
    }

    func tick() {
        let now = Date(), gap = now.timeIntervalSince(lastTick); lastTick = now
        if !testMode {
            let c = loadJSON("config.json", Config()), today = alarmDate(c, now), lead = Double(max(0, min(60, c.vorlauf ?? 0))) * 60
            // Mac hat den Alarm verschlafen (Deckel zu): nicht Stunden später losklingeln
            if ringing && gap > 600 && now >= today.addingTimeInterval(1800) { stop("verpasst, Mac hat geschlafen") }
            if let a = silentUntil, ringing, now >= a { // nicht rechtzeitig gescannt
                silentUntil = nil; startAt = now
                saveState(State(day: dayKey(now), started: true, stopped: false)); log("Alarm startet"); startSound()
            }
            if ringing { ringTick(); return }
            var s = loadJSON("state.json", State())
            let mine = s.day == dayKey(now)
            let due = c.days.contains(isoDay(now)) && now >= today && now < today.addingTimeInterval(1800)
            let resume = mine && s.started && !s.stopped && now < today.addingTimeInterval(3600) // nach Absturz/Neustart weiterklingeln
            if (due && !(mine && s.stopped)) || resume {
                s = State(day: dayKey(now), started: true, stopped: false); saveState(s); start()
            } else if lead > 0 && c.days.contains(isoDay(now)) && now >= today.addingTimeInterval(-lead) && now < today && !(mine && s.stopped) {
                start(silent: today)
            } else {
                // Am Netzteil ab 8 h vor dem Alarm wachhalten, im Akkubetrieb nur die letzten 5 min
                let next = now < today ? today : Calendar.current.date(byAdding: .day, value: 1, to: today)!
                let left = next.timeIntervalSince(now)
                hold(c.days.contains(isoDay(next)) && left < (onAC() ? 8 * 3600 : 300 + lead))
            }
        }
        if ringing { ringTick() }
    }

    func start(silent: Date? = nil) {
        silentUntil = silent; ringing = true; startAt = Date(); hold(true)
        token = (0..<16).map { _ in String(format: "%02x", UInt8.random(in: 0...255)) }.joined()
        task = aufgabe(); spruch = sprueche().randomElement() ?? ""
        log(silent == nil ? "Alarm startet" : "Stille Scan-Phase")
        if listener == nil { startServer() }; showWindow(); if silent == nil { startSound() }; ringTick()
    }

    func startServer() {
        // fester Port, damit die iPad-Station immer dieselbe Adresse hat; im Testmodus ein freier Port
        let port: NWEndpoint.Port = testMode ? .any : (NWEndpoint.Port(rawValue: stationPort()) ?? .any)
        guard let l = try? NWListener(using: .tcp, on: port) else { log("Server-Fehler"); return }
        l.stateUpdateHandler = { [weak self, weak l] st in
            if case .failed(let e) = st, let self, self.listener === l { log("Server: \(e)"); self.listener = nil }
        }
        l.newConnectionHandler = { [weak self] c in
            c.start(queue: .main)
            c.receive(minimumIncompleteLength: 1, maximumLength: 8192) { d, _, _, _ in
                guard let self else { c.cancel(); return }
                let line = d.flatMap { String(data: $0, encoding: .utf8) }?.components(separatedBy: "\r\n").first ?? ""
                let parts = line.split(separator: " ")
                let target = parts.count >= 2 && parts[0] == "GET" ? parts[1].split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false) : []
                self.route(target.first.map(String.init) ?? "", target.count > 1 ? queryItems(String(target[1])) : [:], c)
            }
        }
        l.start(queue: .main); listener = l
    }

    func reply(_ c: NWConnection, _ code: String, _ type: String, _ body: Data, then: (() -> Void)? = nil) {
        var d = "HTTP/1.1 \(code)\r\nContent-Type: \(type)\r\nCache-Control: no-store\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n".data(using: .utf8)!
        d.append(body)
        c.send(content: d, completion: .contentProcessed { _ in c.cancel(); then?() })
    }
    func page(_ msg: String) -> Data {
        "<!doctype html><meta charset=utf-8><meta name=viewport content='width=device-width'><body style='font:700 34px -apple-system;text-align:center;padding:35vh 20px;background:#ffd35c'>\(msg)".data(using: .utf8)!
    }

    func json(_ o: [String: Any]) -> Data { (try? JSONSerialization.data(withJSONObject: o)) ?? Data() }

    func route(_ path: String, _ q: [String: String], _ c: NWConnection) {
        let html = "text/html; charset=utf-8", st = "/k/\(stationKey)"
        if path.hasPrefix("/aus/") {
            let ok = ringing && !token.isEmpty && path == "/aus/\(token)"
            if ok && task != "qr" && !(q["t"].map { spruchOK(spruch, $0) } ?? false) {
                // gescannt, jetzt noch am Handy den Spruch abtippen; ?json=1 für die Android-App
                let f = q["t"].map { fehlerText(spruch, $0) } ?? ""
                if q["json"] != nil { reply(c, "200 OK", "application/json", json(["ok": false, "spruch": spruch, "fehler": f])) }
                else { reply(c, "200 OK", html, spruchSeite(spruch, f, q["t"] ?? "")) }
                return
            }
            let name = loadJSON("config.json", Config()).name.map { ", \($0)" } ?? ""
            let body = q["json"] != nil ? json(["ok": ok]) : page(ok ? "Guten Morgen\(name)! ☀️" : "Dieser Code ist ungültig.")
            reply(c, ok ? "200 OK" : "404 Not Found", q["json"] != nil ? "application/json" : html, body) {
                if ok { self.stop(self.task == "qr" ? "QR-Code gescannt" : "QR-Code gescannt und Spruch abgetippt") }
            }
        } else if path == st + "/tippen" { // Spruch an der iPad-Station abgetippt
            let t = q["t"] ?? "", ok = ringing && task == "text" && spruchOK(spruch, t)
            reply(c, "200 OK", "application/json", json(["ok": ok, "fehler": ok ? "" : fehlerText(spruch, t)])) {
                if ok { self.stop("Spruch an der Station abgetippt") }
            }
        } else if path == st {
            reply(c, "200 OK", html, stationHTML.replacingOccurrences(of: "%KEY%", with: stationKey).data(using: .utf8)!)
        } else if path == st + "/status" {
            let state = ringing ? (silentUntil == nil ? "ring" : "silent") : "idle"
            let until = silentUntil.map { DateFormatter.localizedString(from: $0, dateStyle: .none, timeStyle: .short) } ?? ""
            let j: [String: String] = ["s": state, "u": ringing && task != "text" ? shownURL : "", "until": until, "name": loadJSON("config.json", Config()).name ?? "",
                                       "a": task, "t": ringing && task == "text" ? spruch : ""]
            reply(c, "200 OK", "application/json", json(j))
        } else if path == st + "/qr.png", ringing, task != "text", !shownURL.isEmpty, let img = makeQR(shownURL),
                  let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil),
                  let png = NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:]) {
            reply(c, "200 OK", "image/png", png)
        } else if path == st + "/sound", let u = soundURL(), let d = try? Data(contentsOf: u) {
            let type = ["mp3": "audio/mpeg", "wav": "audio/wav"][u.pathExtension] ?? "audio/mp4"
            reply(c, "200 OK", type, d)
        } else {
            reply(c, "404 Not Found", html, page("Nicht gefunden."))
        }
    }

    func startSound() {
        let sp = builtinSpeaker()
        speakerID = sp?.0
        if oldVolume == nil { oldVolume = sp.flatMap { getVolume($0.0) } }
        player = nil
        // eigener Sound (sound.m4a/mp3/wav) > Morgenstimmung > Piepton als Notlösung
        if let u = soundURL(), let p = try? AVAudioPlayer(contentsOf: u), p.duration > 0 {
            player = p; log("Sound: \(u.lastPathComponent)")
        }
        if player == nil { log("Sound: Piepton"); player = try? AVAudioPlayer(data: makeTone(), fileTypeHint: AVFileType.wav.rawValue) }
        if let u = sp?.1 { player?.currentDevice = u }
        player?.numberOfLoops = -1
        player?.volume = mute ? 0 : 1
        let ok = player?.play() ?? false
        log("Ton läuft: \(ok), Gerät: \(sp?.1 ?? "Standard")")
    }

    func ringTick() {
        guard ringing else { return }
        var a: IOPMAssertionID = 0
        IOPMAssertionDeclareUserActivity("Wecker" as CFString, kIOPMUserActiveLocal, &a)
        if a != 0 { IOPMAssertionRelease(a) }
        if silentUntil == nil && player?.isPlaying != true { startSound() }
        if !mute, silentUntil == nil, let id = speakerID { // in 2 min von 20 % auf 100 %
            setVolume(id, Float(min(1, 0.2 + 0.8 * Date().timeIntervalSince(startAt) / 120)))
        }
        if !windowed && !NSApp.isActive { NSApp.activate(ignoringOtherApps: true); window?.makeKeyAndOrderFront(nil) }
        if listener == nil { startServer() }
        let bis = silentUntil.map { DateFormatter.localizedString(from: $0, dateStyle: .none, timeStyle: .short) }
        if task == "text" { // nur Spruch abtippen, kein QR-Code, kein WLAN nötig
            showSpruch(bis.map { "Guten Morgen! Tippe diesen Satz genau ab, dann bleibt es still.\nSonst klingelt es um \($0)." } ?? "Tippe diesen Satz genau ab und drücke Enter:")
            qr.isHidden = true; field.isHidden = true
        } else if let ip = localIP(), let p = listener?.port?.rawValue, p != 0 {
            noNetSince = nil; field.isHidden = true; hideSpruch(); qr.isHidden = false
            let wie = task == "beide" ? "scannen und am Handy den Spruch abtippen" : "scannen"
            if let a = bis {
                hint.stringValue = "Guten Morgen! Jetzt \(wie), dann bleibt es still.\nSonst klingelt es um \(a)."
            } else {
                hint.stringValue = task == "beide" ? "Kamera auf den Code, Link antippen, Spruch abtippen.\niPhone muss im selben WLAN sein wie dieser Mac."
                    : "Kamera auf den Code, Link antippen.\niPhone muss im selben WLAN sein wie dieser Mac."
            }
            let u = "http://\(ip):\(p)/aus/\(token)"
            if u != shownURL { shownURL = u; qr.image = makeQR(u); if testMode || mute { snap(); log("URL \(u)") } }
        } else {
            if noNetSince == nil { noNetSince = Date() }
            qr.image = nil; shownURL = ""
            hint.stringValue = "Kein WLAN, warte auf Verbindung …"
            if Date().timeIntervalSince(noNetSince!) > 180 { // sonst wäre der Wecker unstoppbar
                if task == "qr" {
                    hint.stringValue = "Kein WLAN. Notfall: Code abtippen und Enter drücken:\n\(token)"
                    field.isHidden = false
                } else { showSpruch("Kein WLAN. Tippe diesen Satz genau ab und drücke Enter:") }
            }
        }
        title.stringValue = DateFormatter.localizedString(from: Date(), dateStyle: .none, timeStyle: .short)
    }

    func snap() { // nur Test: Fensterinhalt als PNG
        guard let i = args.firstIndex(of: "--snap"), i + 1 < args.count, let v = window?.contentView else { return }
        DispatchQueue.main.async {
            v.layoutSubtreeIfNeeded()
            guard let r = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return }
            v.cacheDisplay(in: v.bounds, to: r)
            let f = args[i + 1], n = FileManager.default.fileExists(atPath: f) ? f.replacingOccurrences(of: ".png", with: "-2.png") : f
            try? r.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: n))
        }
    }

    func makeQR(_ s: String) -> NSImage? {
        guard let f = CIFilter(name: "CIQRCodeGenerator") else { return nil }
        f.setValue(s.data(using: .utf8), forKey: "inputMessage"); f.setValue("M", forKey: "inputCorrectionLevel")
        guard let o = f.outputImage?.transformed(by: CGAffineTransform(scaleX: 12, y: 12)),
              let cg = CIContext().createCGImage(o, from: o.extent) else { return nil }
        return NSImage(cgImage: cg, size: NSSize(width: 420, height: 420))
    }

    func showSpruch(_ h: String) {
        hint.stringValue = h
        if spruchLabel.stringValue != spruch { spruchLabel.stringValue = spruch; tipp.stringValue = ""; fehler.stringValue = "" }
        if spruchLabel.isHidden {
            spruchLabel.isHidden = false; tipp.isHidden = false; fehler.isHidden = false
            window?.makeFirstResponder(tipp)
        }
    }
    func hideSpruch() { spruchLabel.isHidden = true; tipp.isHidden = true; fehler.isHidden = true }
    @objc func spruchTyped() {
        if spruchOK(spruch, tipp.stringValue) { stop("Spruch abgetippt") }
        else { fehler.stringValue = fehlerText(spruch, tipp.stringValue) }
    }

    @objc func typed() { if field.stringValue.trimmingCharacters(in: .whitespaces) == token { stop("Notfallcode") } }

    func showWindow() {
        NSApp.setActivationPolicy(.regular)
        let r = windowed ? NSRect(x: 200, y: 100, width: 800, height: 760) : (NSScreen.screens.first?.frame ?? .zero)
        let w = AlarmWindow(contentRect: r, styleMask: windowed ? [.titled] : [.borderless], backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false; w.backgroundColor = .black
        let dawn = Dawn(frame: NSRect(origin: .zero, size: r.size)); dawn.autoresizingMask = [.width, .height]
        if let a = silentUntil { dawn.dayAfter = max(60, CGFloat(a.timeIntervalSinceNow)) }
        w.contentView = dawn
        let ft = Timer(timeInterval: 1.0 / 30, repeats: true) { _ in dawn.needsDisplay = true }
        RunLoop.main.add(ft, forMode: .common); frameTimer = ft
        title.font = .monospacedDigitSystemFont(ofSize: 72, weight: .bold); title.textColor = .black
        hint.font = .systemFont(ofSize: 19, weight: .medium); hint.textColor = .black
        hint.alignment = .center; hint.maximumNumberOfLines = 3
        field.isHidden = true; field.target = self; field.action = #selector(typed)
        field.widthAnchor.constraint(equalToConstant: 420).isActive = true
        qr.widthAnchor.constraint(equalToConstant: 380).isActive = true
        qr.heightAnchor.constraint(equalToConstant: 380).isActive = true
        spruchLabel.font = .systemFont(ofSize: 30, weight: .bold); spruchLabel.textColor = .black; spruchLabel.alignment = .center
        spruchLabel.isSelectable = false // nicht kopierbar
        spruchLabel.preferredMaxLayoutWidth = 640; spruchLabel.widthAnchor.constraint(lessThanOrEqualToConstant: 640).isActive = true
        tipp.font = .systemFont(ofSize: 22); tipp.placeholderString = "Hier abtippen, dann Enter"
        tipp.usesSingleLineMode = false; tipp.cell?.wraps = true; tipp.cell?.isScrollable = false
        tipp.target = self; tipp.action = #selector(spruchTyped)
        tipp.widthAnchor.constraint(equalToConstant: 640).isActive = true
        tipp.heightAnchor.constraint(equalToConstant: 84).isActive = true
        fehler.font = .systemFont(ofSize: 17, weight: .semibold); fehler.textColor = NSColor(srgbRed: 0.63, green: 0.11, blue: 0.06, alpha: 1)
        hideSpruch()
        let st = NSStackView(views: [title, qr, hint, spruchLabel, tipp, fehler, field]); st.orientation = .vertical; st.spacing = 24
        st.translatesAutoresizingMaskIntoConstraints = false
        st.edgeInsets = NSEdgeInsets(top: 28, left: 44, bottom: 36, right: 44)
        st.wantsLayer = true; st.layer?.backgroundColor = NSColor(white: 1, alpha: 0.93).cgColor
        st.layer?.cornerRadius = 32
        st.shadow = NSShadow(); st.layer?.shadowOpacity = 0.25; st.layer?.shadowRadius = 30; st.layer?.shadowOffset = .zero
        dawn.addSubview(st)
        st.centerXAnchor.constraint(equalTo: dawn.centerXAnchor).isActive = true
        st.centerYAnchor.constraint(equalTo: dawn.centerYAnchor).isActive = true
        window = w
        if !windowed {
            w.level = .screenSaver; w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            NSApp.presentationOptions = [.hideDock, .hideMenuBar, .disableProcessSwitching, .disableForceQuit, .disableSessionTermination, .disableHideApplication, .disableAppleMenu]
        }
        NSApp.activate(ignoringOtherApps: true); w.makeKeyAndOrderFront(nil)
    }

    func stop(_ why: String) {
        guard ringing else { return }
        ringing = false; silentUntil = nil; log("Alarm aus: \(why)")
        if !testMode { saveState(State(day: dayKey(Date()), started: true, stopped: true)) }
        if testMode || mute { snap() }
        frameTimer?.invalidate(); frameTimer = nil
        player?.stop(); player = nil
        if !mute, let id = speakerID, let v = oldVolume { setVolume(id, v) }
        oldVolume = nil; shownURL = ""; token = ""; spruch = ""
        NSApp.presentationOptions = []; window?.close(); window = nil
        NSApp.setActivationPolicy(.accessory); hold(false)
        if testMode { DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { NSApp.terminate(nil) } }
    }
}
let app = NSApplication.shared
let delegate = App()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
