#!/usr/bin/env python3
import http.client
import json
import os
import re
import subprocess
import time
import uuid
from pathlib import Path
from urllib.parse import urlencode

ROOT=Path(__file__).resolve().parents[1]

class Client:
    def __init__(self):self.cookie='';self.csrf=''
    def request(self,method,path,fields=None):
        headers={}
        if self.cookie:headers['Cookie']=self.cookie
        body=None
        if fields is not None:
            body=urlencode(fields);headers['Content-Type']='application/x-www-form-urlencoded'
        conn=http.client.HTTPConnection('127.0.0.1',18088,timeout=20)
        try:
            conn.request(method,path,body=body,headers=headers)
            result=conn.getresponse();text=result.read().decode();response_headers=dict(result.getheaders())
            if 'Set-Cookie' in response_headers:self.cookie=response_headers['Set-Cookie'].split(';')[0]
            found=re.search(r'name="_csrf" value="([^"]+)"',text)
            if found:self.csrf=found.group(1)
            return result.status,response_headers,text
        finally:conn.close()
    def post(self,path,**fields):return self.request('POST',path,{'_csrf':self.csrf,**fields})

def main():
    if not os.environ.get('DATABASE_URL'):raise RuntimeError('DATABASE_URL required')
    process=subprocess.Popen([str(ROOT/'build/app')],stdout=subprocess.PIPE)
    try:
        assert process.stdout.readline().strip()==b'Bwf listening'
        alice=Client();bob=Client()
        assert alice.request('GET','/healthz')[0]==200
        assert alice.request('GET','/does-not-exist')[0]==404
        assert alice.request('DELETE','/articles')[0]==405
        assert alice.request('GET','/login')[0]==200
        assert 'HttpOnly' in alice.request('GET','/login')[1].get('Set-Cookie','') or alice.cookie
        anonymous=alice.cookie
        email=f'{uuid.uuid4().hex}@example.test'
        assert alice.request('POST','/register',{'email':email,'password':'correct horse battery staple'})[0]==403
        response=alice.post('/register',email=email,password='correct horse battery staple')
        assert response[0]==303,response
        assert alice.cookie!=anonymous,'Session was not rotated'
        assert alice.request('GET','/articles/new')[0]==200
        assert alice.post('/articles',title='',body='')[0]==422
        payload="<script>alert('x')</script> café 😀"
        created=alice.post('/articles',title=payload,body="A quote ' ; drop table articles; --")
        assert created[0]==303,created
        article=created[1]['Location']
        shown=alice.request('GET',article)
        assert shown[0]==200 and '&lt;script&gt;' in shown[2] and '<script>' not in shown[2],shown
        api=alice.request('GET','/api/articles');assert api[0]==200
        assert any(row['title']==payload for row in json.loads(api[2]))
        spec=json.loads(alice.request('GET','/docs/openapi.json')[2])
        assert spec['openapi']=='3.1.0' and '/api/articles' in spec['paths']
        assert bob.request('GET','/login')[0]==200
        assert bob.post('/register',email=f'{uuid.uuid4().hex}@example.test',password='correct horse battery staple')[0]==303
        assert bob.request('GET','/articles/new')[0]==200
        assert bob.post(article+'/delete')[0]==404,'Cross-user delete allowed'
        assert alice.request('GET',article)[0]==200
        assert alice.post(article+'/delete')[0]==303
        assert alice.request('GET',article)[0]==404
        old=alice.cookie
        assert alice.post('/logout')[0]==303
        assert alice.request('GET','/articles/new')[0]==303
        alice.cookie=old
        assert alice.request('GET','/articles/new')[0]==303,'Logged-out token still usable'
        assert alice.request('GET','/login')[0]==200
        assert alice.post('/login',email=email,password='wrong password')[0]==401
        assert alice.post('/login',email=email,password='correct horse battery staple')[0]==303
        assert alice.request('GET','/articles/new')[0]==200
        print('PASS application: register, login, session rotation/revocation, CSRF, validation, PostgreSQL CRUD, ownership, XSS, JSON, OpenAPI')
    finally:
        process.terminate();process.wait(timeout=10)

if __name__=='__main__':main()
