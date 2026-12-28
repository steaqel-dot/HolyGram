'use strict'
const vm=require('node:vm')
const fs=require('node:fs')
const assert=require('node:assert/strict')
const test=require('node:test')
const html=fs.readFileSync('tools/holygram/Holygram-Signing.html','utf8')
const plan=vm.runInNewContext(html.split('<script>')[1].split('</script>')[0]+'\nplan',Object.create(null))
const app='application-identifier',kc='keychain-access-groups',team='com.apple.developer.team-identifier'
const prefix='ABCDEF0123.',bundle='org.steaqel.HolyGram.Standalone',check='org.steaqel.HolyGram.SignCheck'
const now=Date.parse('2026-06-01T00:00:00Z')
function profile(rule='*'){
 return {ApplicationIdentifierPrefix:[prefix.slice(0,-1)],TeamIdentifier:['TEAMID0001'],
  CreationDate:'2026-01-01',ExpirationDate:'2027-01-01',Platform:['iOS'],ProvisionedDevices:['mock'],
  DeveloperCertificates:[{size:500}],Entitlements:{[app]:prefix+rule,[team]:'TEAMID0001',
  [kc]:[prefix+'*','com.apple.token'],'com.apple.security.application-groups':['group.invalid'],
  'get-task-allow':true,'aps-environment':'development'}}
}
test('different App ID prefix and team, wildcard allowlist yields two isolated outputs',()=>{
 const rows=plan(profile(),now)
 assert.equal(rows.length,2)
 for(const [i,row] of rows.entries()){
  assert.equal(row.bundle,[bundle,check][i])
  assert.ok(row.xml.includes('<key>'+team+'</key><string>TEAMID0001</string>'))
  assert.equal(row.xml.split('<string>'+prefix+row.bundle+'</string>').length,3)
  assert.doesNotMatch(row.xml,/\*|com.apple.token|application-groups|aps-environment|get-task-allow|mock/)
 }
})
test('WOW pattern: unrelated app, wildcard keychain, no output',()=>{
 const p=profile('com.example.other')
 assert.ok(plan(p,now).every(row=>!row.xml && row.reason))
})
for(const [rule,allow] of [[bundle,'10'],[check,'01'],['org.steaqel.*','11'],['org.steaqel.HolyGram.*','11'],
 ['org.steaqel.HolyGramX.*','00'],['*.*','00'],[bundle.toLowerCase(),'00'],['org.stea*','00']]){
 test('scope '+rule,()=>assert.equal(plan(profile(rule),now).map(r=>Number(!!r.xml)).join(''),allow))
}
test('implicit App ID, no unrelated or token group',()=>{
 for(const groups of [undefined,[],['com.apple.token'],['OTHER12345.*'],[prefix+'shared']]){
  const p=profile()
  p.Entitlements[kc]=groups
  for(const r of plan(p,now))assert.ok(r.xml && !r.xml.includes(kc))
 }
})
test('explicit group scoped to Check only',()=>{
 const p=profile()
 p.Entitlements[kc]=[prefix+check]
 const [main,small]=plan(p,now)
 assert.equal(main.explicit,false)
 assert.equal(small.explicit,true)
})
for(const [name,mutate] of Object.entries({
 expired:p=>p.ExpirationDate='2020-01-01',future:p=>p.CreationDate='2028-01-01',
 appstore:p=>p.ProvisionedDevices=[],team:p=>p.TeamIdentifier=['WRONG00000'],
 prefix:p=>p.ApplicationIdentifierPrefix=['WRONG00000'],invalid:p=>p.Entitlements[kc]='*',
 malformed:p=>p.Entitlements[team]='<x/>',os:p=>p.Platform=['tvOS'],cert:p=>p.DeveloperCertificates=[]
})){
 test('refuse '+name,()=>{const p=profile();mutate(p);assert.throws(()=>plan(p,now))})
}
