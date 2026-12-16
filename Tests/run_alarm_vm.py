import os, pathlib, subprocess, time, re, json, uuid, sys, shutil, plistlib
assert os.environ.get('TIMEGLASS_VM_TEST') == '1', 'Run only inside the muted test VM'
base = pathlib.Path(sys.argv[2]).resolve()
phase = sys.argv[1]
app = base / ('TimeglassAlarmQA.app' if phase == 'allowed' else 'TimeglassDeniedQA.app')
assert plistlib.loads((app/'Contents/Info.plist').read_bytes())['CFBundleIdentifier'].startswith('com.moritz.timeglass.alarmqa.'), 'QA bundles only'
exe = app / 'Contents/MacOS/timeglass'
home = base / ('home' if phase == 'allowed' else 'denied-home')
state = home / 'Library/Application Support/Timeglass/timer.json'
state.parent.mkdir(parents=True, exist_ok=True)
if state.exists(): state.unlink()
env = {**os.environ, 'TIMEGLASS_VM_TEST':'1', 'TIMEGLASS_FOCUS_EXECUTABLE':'alarm-focus', 'TIMEGLASS_NOTIFICATION_POLICY':'allow' if phase == 'allowed' else 'deny'}
def stop(label):
    subprocess.run(['launchctl','remove',label], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    if label == 'timeglass-alarm-app':
        subprocess.run(['pkill','-TERM','-f','^'+re.escape(str(exe))+'( |$)'])
def submit(label, args, out, err):
    stop(label)
    pathlib.Path(out).write_text(''); pathlib.Path(err).write_text('')
    subprocess.run(['launchctl','submit','-l',label,'-o',str(out),'-e',str(err),'--',*map(str,args)],check=True)
def launch():
    stop('timeglass-alarm-app')
    (base/(phase+'-app.err')).write_text('')
    subprocess.run(['open','-n','-g','--env',f'TIMEGLASS_TEST_STATE={state}','--stdout',str(base/(phase+'-app.out')),'--stderr',str(base/(phase+'-app.err')),'-a',str(app),'--args','--background'],check=True)
    for _ in range(100):
        p = subprocess.run(['pgrep','-f','^'+re.escape(str(exe))+'( |$)'],capture_output=True,text=True).stdout.strip()
        if p: return p.splitlines()[0]
        time.sleep(.1)
    raise RuntimeError('App did not launch')
def ui(pid,*args): subprocess.run([str(base/'alarm-e2e'),pid,str(state),*args],env=env,check=True)
def status():
    out = subprocess.check_output([str(exe),'--notification-status'],text=True,timeout=12)
    print(out,flush=True)
    return out
def capture(pid):
    out = base/(phase+'-audio.out'); err = base/(phase+'-audio.err')
    submit('timeglass-alarm-audio',['/usr/bin/env','TIMEGLASS_VM_TEST=1',base/'alarm-audio-capture',pid,base/(phase+'-audio.csv'),'100'],out,err)
    for _ in range(200):
        if 'READY' in out.read_text(): return
        if err.stat().st_size: raise RuntimeError(err.read_text())
        time.sleep(.1)
    raise RuntimeError('Capture did not become ready')
def start_focus():
    submit('timeglass-alarm-fullscreen',['/usr/bin/env','TIMEGLASS_VM_TEST=1',base/'alarm-focus'],base/'focus.out',base/'focus.err')
    for _ in range(200):
        if 'READY_FULLSCREEN' in (base/'focus.out').read_text(): break
        time.sleep(.1)
    else: raise RuntimeError('Fullscreen fixture did not enter fullscreen')
start_focus()
pid = launch()
ui(pid,'--ready')
ui(pid,'--prime-permission')
stop('timeglass-alarm-fullscreen')
time.sleep(1)
bundle_id=plistlib.loads((app/'Contents/Info.plist').read_bytes())['CFBundleIdentifier']
ui(pid,'--notification-settings',bundle_id,'allow' if phase == 'allowed' else 'deny')
ui(pid,'--cancel')
start_focus()
pathlib.Path(str(state)+'.events').write_text('')
try:
    capture(pid)
    ui(pid)
finally:
    stop('timeglass-alarm-audio')
    print('TIMER_STATE',state.read_text() if state.exists() else 'absent',flush=True)
    print('APP_ERRORS',(base/(phase+'-app.err')).read_text(),flush=True)
observed = status()
audio_check=subprocess.run(['python3',str(base/'check_alarm_audio.py'),str(base/(phase+'-audio.csv')),str(state)+'.events'])
if audio_check.returncode:
    print(subprocess.check_output(['system_profiler','SPAudioDataType'],text=True),flush=True)
    for setting in [50,0]:
        subprocess.run(['osascript','-e',f'set volume output volume {setting} with output muted'],check=True)
        out=base/f'calibrate-{setting}.out'; err=base/f'calibrate-{setting}.err'; data=base/f'calibrate-{setting}.csv'
        submit('timeglass-alarm-audio',['/usr/bin/env','TIMEGLASS_VM_TEST=1',base/'alarm-audio-capture',pid,data,'8'],out,err)
        time.sleep(2)
        subprocess.run(['/usr/bin/afplay','/System/Library/Sounds/Sosumi.aiff'],check=True)
        time.sleep(2)
        stop('timeglass-alarm-audio')
        rows=[float(row.split(',')[2]) for row in data.read_text().splitlines()]
        print('CALIBRATION',setting,'peak',max(rows,default=0),'samples',len(rows),'stderr',err.read_text(),flush=True)
    raise RuntimeError('Audio capture failed; calibrated known sound before stopping')
assert ('authorization=2' if phase == 'allowed' else 'authorization=1') in observed, 'Notification policy not exercised'
if phase == 'allowed':
    ui(pid,'--start-and-hide')
    deadline = time.monotonic()+8
    while time.monotonic()<deadline:
        if 'pending=1 withSound=1' in status(): break
        time.sleep(.2)
    else: raise RuntimeError('Missing sound-enabled fallback')
    stop('timeglass-alarm-app')
    deadline = time.monotonic()+25
    while time.monotonic()<deadline:
        output = status()
        if 'pending=0' in output and 'delivered=1 withSound=1' in output: break
        time.sleep(.5)
    else: raise RuntimeError('Quit fallback did not deliver')
    pid=launch(); ui(pid,'--restore','--restored-label','12s timer')
    for offset in [3,-5]:
        stop('timeglass-alarm-app')
        state.write_text(json.dumps({'id':str(uuid.uuid4()),'deadline':time.time()-978307200+offset,'input':'2pm Restored meeting','label':'Restored meeting'}))
        pid=launch(); ui(pid,'--restore')
stop('timeglass-alarm-app')
print('PASS phase '+phase,flush=True)
