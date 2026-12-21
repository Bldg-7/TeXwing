"""Run JS and Rust as separate macOS processes, alternating order to reduce drift."""
import csv
import os
from pathlib import Path
from statistics import median
import subprocess

root = Path(__file__).resolve().parent
variants = ['js', 'rust']
fields = 'base spotlight90 spotlight_idle palette90 palette450 palette_idle'.split()
runs = ['mixed', 'direct']
N=5
rows = []
with (root / 'samples.csv').open('w', newline='') as f:
    writer = csv.writer(f)
    writer.writerow(['run','path','variant',*fields,'hits'])
    for iteration in range(N):
        for mode in runs if iteration % 2 == 0 else reversed(runs):
            for variant in variants if (iteration + runs.index(mode)) % 2 == 0 else reversed(variants):
                command=['./MeasurePalette']
                if mode=='direct':
                    command.append('--direct')
                result=subprocess.check_output(command,cwd=root/variant,text=True,env={**os.environ,'TMPDIR':str(root)})
                data=[int(x) for x in result.strip().split(',')]
                assert len(data)==len(fields)+1
                if mode=='direct':
                    assert data[1:3] == [0,0] and data[-1]==0
                else:
                    assert data[-1] > 0
                writer.writerow([iteration+1,mode,variant,*data])
                f.flush()
                rows.append(dict(zip(fields+['hits'],data),iteration=iteration+1,mode=mode,variant=variant))
                print(iteration+1,mode,variant,*data,flush=True)
print('Memory footprint in decimal MB')
with (root / 'medians.csv').open('w',newline='') as f:
    writer=csv.writer(f)
    writer.writerow(['path','phase','js_MB','rust_MB','difference_of_medians_MB','paired_difference_median_MB'])
    for mode in runs:
        for field in fields:
            if field.startswith('spotlight') and mode=='direct':continue
            js,rs=[[v[field] for v in rows if v['variant']==variant and v['mode']==mode] for variant in variants]
            assert len(js)==len(rs)==N
            stats=[median(js),median(rs),median(js)-median(rs),median(a-b for a,b in zip(js,rs))]
            out=[mode,field,*[f"{v/1e6:.3f}" for v in stats]]
            writer.writerow(out);print(*out)
        for variant in variants: print(mode,variant,'hits',sorted(set(v['hits'] for v in rows if v['mode']==mode and v['variant']==variant)))
