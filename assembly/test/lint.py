# Looks for slips the assembler does not see. Usage: lint.py FOLDER
# Looks for calls whose later arguments use a register an earlier one has filled already, and for other slips.
import re,sys,glob
order=['rdi','rsi','rdx','rcx','r8','r9']
names={'rdi':['rdi','edi','dil'],'rsi':['rsi','esi','sil'],'rdx':['rdx','edx','dl'],'rcx':['rcx','ecx','cl'],'r8':['r8','r8d'],'r9':['r9','r9d']}
bad=0
def split(s):
    out=[];d=0;q=False;c=''
    for ch in s:
        if ch=='"': q=not q
        if ch==',' and not q: out.append(c.strip()); c=''; continue
        c+=ch
    out.append(c.strip()); return out
for f in sorted(glob.glob(sys.argv[1]+'/*.s')):
    fn='';kind='';loc=0
    for n,l in enumerate(open(f),1):
        code=l.split('#')[0].rstrip()
        m=re.match(r'\s*(fn|leaf)\s+(\w+)(?:,\s*(\d+))?',code)
        if 'v2/' in code: continue
        if m: fn=m[2]; loc=int(m[3] or 0); kind=m[1]
        for v in re.findall(r'\bv(\d+)\b',code):
            if kind=='fn' and fn and int(v)>=max(loc,0) and not code.strip().startswith('.set'):
                print(f'{f}:{n}: v{v} but {fn} has {loc} locals'); bad+=1
        m=re.match(r'\s*\.set\s+\w+,\s*v(\d+)',code)
        if m and int(m[1])>=loc: print(f'{f}:{n}: v{m[1]} but {fn} has {loc} locals'); bad+=1
        m=re.match(r'\s*(?:\d+:\s*)?inv\s+(.*)',code)
        if m:
            args=split(m[1])[1:]
            filled=[]
            for i,a in enumerate(args):
                for r in filled:
                    if any(re.search(r'\b'+x+r'\b',a) for x in names[r]):
                        print(f'{f}:{n}: {code.strip()}  uses {r}'); bad+=1
                if a!='' and a!=order[i]: filled.append(order[i])
        if re.match(r'\s*(xr|req|req_begin|xr_begin)\s.*\b[re]di\b',code): print(f'{f}:{n}: rdi is lost: {code.strip()}'); bad+=1
        if kind=='leaf' and re.search(r'^\s*done\b',code): print(f'{f}:{n}: done in leaf {fn}'); bad+=1
        if kind=='leaf' and re.search(r'^\s*(yes|no|fail_ .*)$',code): print(f'{f}:{n}: yes/no in leaf {fn}'); bad+=1
print(bad,'slips')
