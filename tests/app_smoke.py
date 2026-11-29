#!/usr/bin/env python3
import http.client
import json
import os
import re
import socket
import subprocess
import time
import uuid
import yaml
from contextlib import contextmanager
from html import escape
from pathlib import Path
from urllib.parse import urlencode

ROOT=Path(__file__).resolve().parents[1]

def free_port():
    with socket.socket() as s:
        s.bind(("127.0.0.1", 0))
        return s.getsockname()[1]

PORT = free_port()

class Client:
    def __init__(self):self.cookie='';self.csrf=''
    def request(self,method,path,fields=None,headers=None):
        headers=dict(headers or {})
        if self.cookie:headers['Cookie']=self.cookie
        body=None
        if fields is not None:
            body=urlencode(fields);headers['Content-Type']='application/x-www-form-urlencoded'
        conn=http.client.HTTPConnection('127.0.0.1',PORT,timeout=20)
        try:
            conn.request(method,path,body=body,headers=headers)
            result=conn.getresponse();text=result.read().decode();response_headers=dict(result.getheaders())
            if 'Set-Cookie' in response_headers:self.cookie=response_headers['Set-Cookie'].split(';')[0]
            found=re.search(r'name="_csrf" value="([^"]+)"',text)
            if found:self.csrf=found.group(1)
            return result.status,response_headers,text
        finally:conn.close()
    def post(self,path,**fields):return self.request('POST',path,{'_csrf':self.csrf,**fields})

@contextmanager
def running_app(env=None):
    process=subprocess.Popen([str(ROOT/'build/test-journal')],stdout=subprocess.PIPE,env=dict(os.environ if env is None else env, BWF_TEST_PORT=str(PORT)),cwd=ROOT)
    try:
        assert process.stdout.readline().strip()==b'Bwf listening'
        yield
    finally:
        process.terminate();process.wait(timeout=10)

def without_database():
    env=dict(os.environ,DATABASE_URL='host=127.0.0.1 port=1 dbname=postgres connect_timeout=2')
    with running_app(env):
        guest=Client()
        status, headers, body=guest.request('GET','/healthz')
        assert status==200 and body=='ok' and 'Set-Cookie' not in headers
        status, headers, body=guest.request('HEAD','/healthz')
        assert status==200 and body=='' and headers['Content-Length']=='2'
        status, headers, payload = guest.request('GET', '/docs/openapi.json')
        assert status == 200 and 'Set-Cookie' not in headers
        contract = ROOT / 'examples/canonical/Application/Journal.openapi.yaml'
        assert json.loads(payload) == yaml.safe_load(contract.read_text())
        for query in ('page=wrong', 'page=4294967296', 'page=0&page=1', 'feed=typo'):
            status, headers, _ = guest.request('GET', '/?' + query)
            assert status == 400 and 'Set-Cookie' not in headers
        status, headers, body=guest.request('GET','/static/app.css')
        assert status==200 and headers['Content-Type']=='text/css; charset=utf-8'
        assert 'Set-Cookie' not in headers
        assert '.flex{display:flex}' in body
        assert '.gap-6{' in body and '.whitespace-pre-wrap{white-space:pre-wrap}' in body
        assert '@import "tailwindcss' not in body
        assert guest.request('GET','/does-not-exist')[0]==404
        status, headers, _=guest.request('PUT','/login')
        assert status==405 and set(headers['Allow'].split(', '))=={'GET','HEAD','POST'}
        status, headers, _=guest.request('GET','/articles/new')
        assert status==303 and headers['Location']=='/login' and 'Set-Cookie' not in headers
        assert guest.request('GET','/login')[0]==500
        print('PASS routing, HEAD and session-free endpoints with PostgreSQL unavailable')

def assert_layout(status, page, title):
    escaped_title = escape(title).replace('&#x27;', '&#39;')
    assert status==200 and page.startswith('<!doctype html><html lang="en">')
    assert page.count('<!doctype html>')==1 and page.count('<main>')==1
    assert page.count('<nav aria-label="Main navigation" class="flex items-center gap-6">')==1
    assert f'<title>{escaped_title}</title>' in page
    assert '<link rel="stylesheet" href="/static/app.css">' in page

def main():
    if not os.environ.get('DATABASE_URL'):raise RuntimeError('DATABASE_URL required')
    without_database()
    with running_app():
        alice=Client();bob=Client()
        status, _, page=alice.request('GET','/')
        assert_layout(status, page, 'Bwf / Journal')
        assert 'name="_csrf"' not in page
        assert alice.request('GET','/healthz')[0]==200
        assert alice.request('GET','/does-not-exist')[0]==404
        assert alice.request('DELETE','/articles')[0]==405
        assert alice.request('POST','/articles/new',{})[0]==405
        status, headers, page=alice.request('GET','/login')
        assert_layout(status, page, 'Sign in')
        assert alice.csrf and re.findall(r'name="_csrf" value="([^"]+)"',page)==[alice.csrf]
        assert 'HttpOnly' in headers['Set-Cookie']
        assert 'SameSite=Lax' in headers['Set-Cookie']
        status, headers, _ = alice.request('POST', '/article/test/favorite', {'_csrf': alice.csrf}, {'HX-Request': 'true'})
        assert status == 200 and headers['HX-Redirect'] == '/login'
        anonymous=alice.cookie
        anonymous_csrf=alice.csrf
        assert alice.request('POST','/articles')[0]==400
        assert alice.request('POST','/articles',{'title':'Missing CSRF'})[0]==403
        status, headers, _=alice.post('/articles',title='Anonymous')
        assert status==303 and headers['Location']=='/login' and alice.cookie==anonymous
        username=f'writer_{uuid.uuid4().hex}'
        email=f'{username}@example.test'
        assert alice.request('POST','/register',{'email':email,'password':'correct horse battery staple'})[0]==403
        response=alice.post('/register',username=username,email=email,password='correct horse battery staple')
        assert response[0]==303 and response[2]=='',response
        assert alice.cookie!=anonymous,'Session was not rotated'
        status, _, page=alice.request('GET','/articles/new')
        assert_layout(status, page, 'Write an article')
        assert alice.csrf!=anonymous_csrf and re.findall(r'name="_csrf" value="([^"]+)"',page)==[alice.csrf]
        assert alice.post('/articles',title='',body='')[0]==422
        payload="<script>alert('x')</script> café 😀"
        created=alice.post('/articles',title=payload,description='A demo story',tags='bend, postgres',body="A quote ' ; drop table articles; --")
        assert created[0]==303,created
        article=created[1]['Location']
        slug=article.rsplit('/',1)[-1]
        assert article.startswith('/article/') and uuid.UUID(slug[-36:]).version==4
        shown=alice.request('GET',article)
        assert_layout(shown[0], shown[2], payload)
        assert set(re.findall(r'name="_csrf" value="([^"]+)"',shown[2]))=={alice.csrf}
        assert shown[0]==200 and '&lt;script&gt;' in shown[2] and '<script>' not in shown[2],shown
        status, _, home=alice.request('GET','/')
        assert_layout(status, home, 'Bwf / Journal')
        assert f'<a href="{article}">' in home and '&lt;script&gt;' in home
        api=alice.request('GET','/api/articles');assert api[0]==200
        row=next(row for row in json.loads(api[2]) if row['title']==payload)
        assert set(row) == {'id', 'title', 'body', 'author_id'}
        assert uuid.UUID(row['id']).version==uuid.UUID(row['author_id']).version==4
        assert alice.request('GET','/articles/'+row['id'])[0]==200
        spec=json.loads(alice.request('GET','/docs/openapi.json')[2])
        assert spec['openapi']=='3.1.0' and '/api/articles' in spec['paths']
        assert bob.request('GET','/login')[0]==200
        assert bob.post('/register',username='duplicate_'+username,email=email,password='correct horse battery staple')[0]==409
        assert bob.post('/login',email=f'{uuid.uuid4().hex}@example.test',password='correct horse battery staple')[0]==401
        fan=f'fan_{uuid.uuid4().hex}'
        assert bob.post('/register',username=fan,email=f'{fan}@example.test',password='correct horse battery staple')[0]==303
        assert bob.request('GET','/articles/new')[0]==200
        assert 'Edit article' not in bob.request('GET',article)[2]
        assert bob.post(article+'/delete')[0]==404,'Cross-user delete allowed'
        assert bob.request('GET','/editor/'+slug)[0]==404
        assert bob.post('/editor/'+slug,title='Wrong owner',description='Unauthorized',body='Wrong owner')[0]==404
        assert alice.request('GET','/editor/'+slug)[0]==200
        assert alice.post('/editor/'+slug,title=payload,description='Revised summary',body='**Markdown**',tags='bend, postgres')[0]==303
        assert 'Revised summary' in alice.request('GET',article)[2]
        assert article in alice.request('GET','/?tag=bend')[2]
        assert article not in alice.request('GET','/?tag=missing')[2]
        assert article not in bob.request('GET','/?feed=following')[2]
        assert bob.request('GET','/profile/'+username)[0]==200
        assert bob.post('/profile/'+username+'/follow')[0]==303
        assert article in bob.request('GET','/?feed=following')[2]
        assert bob.post('/profile/'+username+'/unfollow')[0]==303
        assert article not in bob.request('GET','/?feed=following')[2]
        hx = {'HX-Request': 'true'}
        assert bob.request('POST', article+'/favorite', {}, hx)[0] == 403
        for action, label in [('favorite', 'Remove favorite'), ('unfavorite', 'Favorite article')]:
            status, headers, control = bob.request('POST', article+'/'+action, {'_csrf': bob.csrf}, hx)
            assert status == 200 and control.startswith('<form ') and control.endswith('</form>')
            assert 'hx-push-url="false"' in control
            assert label in control and f'name="_csrf" value="{bob.csrf}"' in control
            assert 'HX-Request' in headers['Vary']
        assert bob.post(article+'/favorite')[0]==303
        assert 'Remove favorite' in bob.request('GET',article)[2]
        assert article in bob.request('GET','/profile/'+fan+'/favorites')[2]
        assert bob.post(article+'/unfavorite')[0]==303
        assert article not in bob.request('GET','/profile/'+fan+'/favorites')[2]
        assert bob.post(article+'/comments',body='A reader comment')[0]==303
        comment_page=bob.request('GET',article)[2]
        assert 'A reader comment' in comment_page
        comment=re.search(r'name="comment" value="(\d+)"',comment_page)[1]
        assert alice.post(article+'/comments/delete',comment=comment)[0]==404
        assert bob.post(article+'/comments/delete',comment=comment)[0]==303
        assert 'A reader comment' not in bob.request('GET',article)[2]
        assert alice.request('GET','/settings')[0]==200
        new_name=username+'_edited'
        assert alice.post('/settings',username=new_name,email=email,bio='Writes about Bend',image='',password='new password 123')[0]==303
        profile=alice.request('GET','/profile/'+new_name)
        assert profile[0]==200 and 'Writes about Bend' in profile[2] and article in profile[2]
        unique_tag='page-'+uuid.uuid4().hex
        paged_articles=[]
        for index in range(11):
            published=alice.post('/articles',title=f'Pagination example {index}',description='Paging',body='Paging',tags=unique_tag)
            assert published[0]==303,published
            paged_articles.append(published[1]['Location'])
        status, _, first_page=alice.request('GET',f'/?tag={unique_tag}')
        assert status==200 and first_page.count('class="entry-card"')==10
        assert paged_articles[0] not in first_page and f'/?tag={unique_tag}&amp;page=1' in first_page
        status, _, second_page=alice.request('GET',f'/?tag={unique_tag}&page=1')
        assert status==200 and second_page.count('class="entry-card"')==1 and paged_articles[0] in second_page
        path = f'/?tag={unique_tag}&page=1'
        status, headers, fragment = alice.request('GET', path, headers=hx)
        assert status == 200 and re.match(r'<div\b[^>]* id="article-feed"(?=[ >])', fragment)
        assert '<main>' not in fragment and paged_articles[0] in fragment
        status, headers, restored = alice.request('GET', path, headers={**hx, 'HX-History-Restore-Request': 'true'})
        assert_layout(status, restored, 'Bwf / Journal')
        assert 'HX-History-Restore-Request' in headers['Vary']
        for paged_article in paged_articles:
            assert alice.post(paged_article+'/delete')[0]==303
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
        assert alice.post('/login',email=email,password='new password 123')[0]==303
        assert alice.request('GET','/articles/new')[0]==200
        print('PASS application: register, login, session rotation/revocation, CSRF, validation, article CRUD, profiles, follows, favorites, comments, settings, tags, pagination, ownership, XSS, JSON, OpenAPI')

if __name__=='__main__':main()
