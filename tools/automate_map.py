#!/usr/bin/env python3
"""One command rebuilds reusable assets, placements and native terrain ZIP from saved sources or reference image."""
import argparse, subprocess, tempfile, shutil, sys, os
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
p = argparse.ArgumentParser()
p.add_argument('--theme', choices=['village', 'tropical', 'coastal_altar'], default='coastal_altar')
p.add_argument('--seed', type=int)
p.add_argument('--reference', type=Path)
p.add_argument('--output')
p.add_argument('--qa', action='store_true', default=True)
p.add_argument('--render', action='store_true')
p.add_argument('--godot', default='godot')
a = p.parse_args()

if a.theme == 'coastal_altar':
    out = a.output or 'maps/coastal_altar'
    cmd = [sys.executable, str(ROOT / 'tools' / 'auto_reference_builder.py'), '--output', out]
    if a.reference:
        cmd += ['--reference', str(a.reference)]
    subprocess.run(cmd, check=True)
    if a.qa:
        subprocess.run([sys.executable, str(ROOT / 'tools' / 'qa_10_agents.py')], check=True)
    print('Ready (Coastal Altar + 10-Agent QA): ' + str(ROOT / out / 'layout.json'))
else:
    if a.seed is None:
        a.seed = 875 if a.theme == 'tropical' else 862
    if a.output is None:
        a.output = 'maps/tropical_village' if a.theme == 'tropical' else 'maps/village'
    builder = 'build_tropical.py' if a.theme == 'tropical' else 'build_village.py'
    subprocess.run([sys.executable, str(ROOT / 'tools' / builder), '--seed', str(a.seed), '--output', a.output], check=True)
    with tempfile.TemporaryDirectory(prefix='atlas-core-') as classes:
        jar = ROOT / 'authoring/lib/json.jar'
        sources = list((ROOT / 'authoring/native_core').glob('*.java'))
        compiler = ['javac'] if shutil.which('javac') else ['java', '-m', 'jdk.compiler/com.sun.tools.javac.Main']
        subprocess.run(compiler + ['-cp', str(jar), '-d', classes] + [str(s) for s in sources], check=True)
        cp = str(jar) + os.pathsep + classes
        subprocess.run(['java', '-cp', cp, 'com.atlas.cliffeditor.BakeVillageMap', str(ROOT / a.output / 'terrain-v8.json'), str(ROOT / 'demo/demo-map.zip'), str(ROOT / a.output / 'terrain.zip')], check=True)
    print('Ready: ' + str(ROOT / a.output / 'layout.json'))

if a.render:
    out_dir = a.output or ('maps/coastal_altar' if a.theme == 'coastal_altar' else ('maps/tropical_village' if a.theme == 'tropical' else 'maps/village'))
    subprocess.run([a.godot, '--headless', '--path', str(ROOT), '--editor', '--import'], check=True)
    subprocess.run([a.godot, '--path', str(ROOT), '--audio-driver', 'Dummy', '--rendering-method', 'gl_compatibility', '--', '--capture-village', '--layout=res://' + out_dir + '/layout.json'], check=True)
    print('Rendered layered PNGs and preview into ' + str(ROOT / out_dir))
