"""Seeded OpenAPI generation and native Bend codec property tests (offline)."""

import argparse
from copy import deepcopy
import json
import os
from pathlib import Path
import random
import subprocess
import sys
from tempfile import TemporaryDirectory

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / 'scripts'))
from bsx import bend_source
from openapi_routes import Contract
from openapi_schema import type_name

STRINGS = ['', 'a/b~', 'on', 'é🙂', '"\\\n', 'null']
FIELDS = ['name', 'line-1', 'type', 'bwf_name', 'é', 'x/y', 'a~b']
INTEGERS = [-2**63, -123, 0, 2**53+1, 2**63-1]
REJECT = object()


def specimen(rng, depth):
    kind = rng.choice(['null', 'string', 'enum', 'integer', 'boolean', 'number'] +
                      (['array', 'map', 'record', 'nullable'] if depth else []))
    if kind == 'array':
        item, value = specimen(rng, depth-1)
        return {'type':'array', 'items':item}, [value] * rng.randrange(1,4)
    if kind == 'map':
        item, value = specimen(rng, depth-1)
        return {'type':'object','additionalProperties':item}, {rng.choice(FIELDS):value}
    if kind == 'record':
        fields = rng.sample(FIELDS, 3)
        items = [specimen(rng,depth-1) for _ in fields]
        return ({'type':'object','additionalProperties':False,'required':[fields[0]],
                 'properties':{key:item for key,(item,_) in zip(fields,items)}},
                {key:val for key,(_,val) in zip(fields,items) if key==fields[0] or rng.randrange(2)})
    if kind == 'nullable':
        schema,value=specimen(rng,depth-1)
        if isinstance(schema.get('type'),str) and schema['type'] != 'null' and 'enum' not in schema:
            return dict(schema,type=[schema['type'],'null']), rng.choice([value,None])
        return schema,value
    if kind=='enum':
        return {'type':'string','enum':['on','off','in-progress','+1']}, rng.choice(['on','off','in-progress','+1'])
    if kind=='integer':
        return {'type':'integer','format':'int64'},rng.choice(INTEGERS)
    values={'boolean':[True,False], 'string':STRINGS, 'null':[None], 'number':[-12.75,1e-30,9.5e125]}
    return {'type':kind},rng.choice(values[kind])


def document(schemas, version='3.1.0'):
    refs = [{'type':'object','properties':{'payload':{'$ref':'#/components/schemas/'+name.replace('~','~0').replace('/','~1')}}} for name in schemas]
    paths={}
    for i, schema in enumerate(refs):
        schema['required']=['payload']
        media={'application/json':{'schema':schema}}
        paths['/r'+str(i)]={'post':{'operationId':'test/codec-'+str(i),
            'requestBody':{'required':True,'content':media},'responses':{'200':{'description':'OK','content':media}}}}
    return {'openapi':version,'info':{'title':'Codec properties','version':'1'},'paths':paths,'components':{'schemas':schemas}}


def native(directory, doc, cases, seed):
    (directory/'api.json').write_text(json.dumps(doc, ensure_ascii=False))
    contract=Contract.from_document(doc)
    chunks=['import Base','import ./api.json as Api','import ../../../libs/json/Json.bend as Json']
    arms=[]
    for i,op in enumerate(contract.operations.values()):
        name=op.name[0].upper()+op.name[1:]
        chunks.append(f'''
def check{i}(value: Json.Json) -> String:
  match Api.read_json_{name}Input(value):
    case Fail{{_}}: "!"
    case Done{{row}}: Result.default(&2, &2, String, String, Json.render(Api.json_{name}Input(row)), "render failed")
''')
        arms.append(f'    case "{i}": check{i}(value)')
    chunks.append('def select_case(name: String, value: Json.Json) -> String:\n  match name:\n'+'\n'.join(arms)+'\n    case _: "unknown"')
    chunks.append('''
def main() -> IO(Unit):
  do IO<Unit>:
    name : String <- IO.try(String, IO.get_env("BWF_TEST_SCHEMA"))
    raw : String <- IO.try(String, IO.get_env("BWF_TEST_JSON"))
    IO.print(select_case(name, Result.default(&2, &2, String, Json.Json, Json.parse(raw), Json.Null{})))
''')
    entry=directory/'Probe.bend'
    entry.write_text('\n'.join(chunks))
    with bend_source(entry,None,{}) as staged:
        binary=directory/'probe'
        result=subprocess.run(['bend',staged,'-o',binary],capture_output=True,text=True,timeout=180)
        assert result.returncode==0, result.stdout+result.stderr
    for i,raw,want in cases:
        result=subprocess.run([binary],env=dict(os.environ,BWF_TEST_SCHEMA=str(i),BWF_TEST_JSON=raw),capture_output=True,text=True,timeout=10)
        got=result.stdout.strip()
        assert result.returncode==0 and ((got=='!' and want is REJECT) or
            (want is not REJECT and got!='!' and json.loads(got)==want)), (seed,i,raw,got,result.stderr)


def cases_for(i,value):
    wire={'payload':value}
    return [(i,json.dumps(wire,ensure_ascii=False),wire),(i,'{}',REJECT),(i,'[]',REJECT),
            (i,'{"payload":0,"payload":0}',REJECT)]


def run(seed, count, runtime):
    rng=random.Random(seed)
    compiled=[]
    for i in range(count):
        schema,value=specimen(rng,4)
        name=rng.choice(FIELDS)+'/model~'+str(i)
        doc=document({name:schema})
        source=Contract.from_document(doc).source({})
        assert 'def read_json_' in source and 'def json_' in source
        if i<runtime:
            compiled.append((name,schema,value))
    fixed=[
        ('int64',{'type':'integer','format':'int64'},INTEGERS,[-2**63-1,2**63,True,'1']),
        ('unbounded',{'type':'integer'},[10**100,-10**100],['2',False]),
        ('wire-map',{'type':'object','additionalProperties':{'type':['string','null']}},[{'é':'on','x/y':None},{}],[{'bad':False},[]]),
        ('free-map',{'type':'object'},[{'a':[42,None,{}]},{}],[None,[]]),
        ('opt',{'type':'object','additionalProperties':False,'properties':{'on':{'type':['boolean','null']}}},[{}, {'on':None},{'on':False}],[{'on':1},{'off':False}]),
        ('only-null',{'type':'null'},[None],[0,False]),
        ('decimal',{'type':'number'},[1e200,-0.25,2**53+1],['1',True]),
        ('one',{'oneOf':[{'type':'string'},{'type':'null'}]},['x',None],[{}]),
        ('enum',{'type':['string','null'],'enum':['on','in-progress',None]},['on',None,'in-progress'],['off',True]),
    ]
    compiled.extend((name,schema,good[0]) for name,schema,good,_ in fixed)
    by_name={name:(good,bad) for name,_,good,bad in fixed}
    total=0
    for offset in range(0,len(compiled),8):
        batch=compiled[offset:offset+8]
        cases=[]
        for i,(name,schema,value) in enumerate(batch):
            cases.extend(cases_for(i,value))
            good,bad=by_name.get(name,([],[]))
            for v in good:
                cases.append((i,json.dumps({'payload':v}),{'payload':v}))
            for v in bad:
                cases.append((i,json.dumps({'payload':v}),REJECT))
        with TemporaryDirectory(dir=ROOT/'examples/openapi') as folder:
            native(Path(folder),document({n:s for n,s,_ in batch}),cases,seed)
        total+=len(cases)
    print(f'PASS seed={seed}: {count} generated contracts, {len(compiled)} native codec pairs, {total} runtime cases',flush=True)


if __name__=='__main__':
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--seed',type=int, default=1729)
    parser.add_argument('--schemas',type=int,default=128)
    parser.add_argument('--native',type=int,default=8)
    args=parser.parse_args()
    run(args.seed,args.schemas,args.native)
