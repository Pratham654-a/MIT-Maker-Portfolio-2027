import {registerHooks,stripTypeScriptTypes} from 'node:module';
import {readFileSync} from 'node:fs';
import {createHash} from 'node:crypto';
import assert from 'node:assert/strict';
const root=new URL('./src/engine/',import.meta.url);
registerHooks({resolve(s,c){let u=new URL(s,c.parentURL);if(!u.href.startsWith(root.href))throw Error(s);if(!u.pathname.endsWith('.ts'))u.pathname+='.ts';return {url:u.href,shortCircuit:true}},load(u){return {shortCircuit:true,format:'module',source:stripTypeScriptTypes(readFileSync(new URL(u),'utf8'))}}});
const get=s=>import(new URL(s,root).href);
const {runAlgorithm}=await get('scheduler/algorithms'),{prepareScenario,pcadsWeightsFromObjective}=await get('scheduler/model'),{generateWorkload,generateCapacity}=await get('workload'),{matchedService}=await get('finance'),{materializeScenario}=await get('scenarios');
const {workload,events,weights}=materializeScenario('standard-enterprise');
const digest=x=>createHash('sha256').update(JSON.stringify(x)).digest('hex');
const sum=(a,k)=>a.reduce((s,x)=>s+x[k],0);
const id=x=>[x.id,x.index,x.tokens,x.priority,x.arrivalTime,x.deadline];
const flags=x=>[...id(x),x.status,x.validated,x.rejected,x.onTime];
const data=[],cases=[],traces=[];
const plan=JSON.parse(readFileSync(new URL('./design.json',import.meta.url),'utf8'));
const groups=process.argv.includes('--holdout')?[['holdout',plan.holdout]]:Object.entries(plan.groups);
for(const [group,mod] of groups){
 const seeds=group==='holdout'?plan.holdoutSeeds:plan.exploratorySeeds;
 for(const [i,seed] of seeds.entries()){
  const c={...workload,...mod,seed};
  const s=prepareScenario(c,generateCapacity(c),generateWorkload(c),events),hash=digest(s);
  let base,edf;
  for(let algorithm of ['fcfs','edf','pcads']){
   const r=runAlgorithm(algorithm,s,{weights}),m=r.metrics,o=r.taskOutcomes,b=r.buckets;
   if(!i&&algorithm==='fcfs'&&group==='standard')console.error(JSON.stringify({workload,weights,pcads:pcadsWeightsFromObjective(weights),events,m}));
   base??=o;if(algorithm==='edf')edf=o;
   const completed=o.filter(x=>x.status==='completed'),onTime=o.filter(x=>x.completedAt!==null&&x.completedAt<=x.deadline);
   const overflow=sum(b,'overflowTokens'),used=sum(b,'prepaidUsed'),available=sum(b,'prepaidAvailable');
   const eq=a=>a.some(x=>x.validated)&&a.every((x,j)=>JSON.stringify(flags(x))===JSON.stringify(flags(o[j])));
   assert.equal(eq(base),matchedService(base,o));assert.deepEqual(s.tasks.map(id),o.map(id));
   assert.equal(digest(s),hash);assert.equal(m.completedTasks,completed.length);assert.equal(m.deadlineViolations,o.length-onTime.length);
   assert.ok(b.every(x=>x.prepaidUsed>=0&&x.unusedPrepaid>=0&&x.prepaidUsed+x.unusedPrepaid===x.prepaidAvailable&&x.prepaidUsed+x.overflowTokens===x.scheduledTokens));
   assert.equal(used+overflow,m.consumedTokens);assert.ok(Math.abs(c.prepaidFixedCost+c.overflowPricePerMillion*overflow/1e6-m.totalEstimatedCost)<1e-9);
   const arrivals=new Map(s.tasks.map(x=>[x.id,x.arrivalTime]));assert.ok(r.schedule.every(x=>x.period>=arrivals.get(x.taskId)&&x.tokens===x.prepaidTokens+x.overflowTokens));
   let again=runAlgorithm(algorithm,s,{weights});assert.deepEqual(again.taskOutcomes,o);assert.deepEqual(again.buckets,b);
   const diff=edf?o.findIndex((x,j)=>JSON.stringify(flags(x))!==JSON.stringify(flags(edf[j]))):-1;
   if(diff>=0&&algorithm==='pcads'&&!i)cases.push({group,seed,edf:flags(edf[diff]),pcads:flags(o[diff])});
   if(!i&&group==='standard')traces.push({algorithm,b,example:r.schedule.slice(0,3)});
   const failed=o.filter(x=>x.status==='failed').length;
   const byTask=new Map(),last=new Map();
   for(const x of r.schedule){
     assert(x.period>=0&&x.period<c.periods&&x.tokens>0);
     byTask.set(x.taskId,(byTask.get(x.taskId)??0)+x.tokens);
     last.set(x.taskId,Math.max(last.get(x.taskId)??-1,x.period));
   }
   assert.equal(new Set(o.map(x=>x.id)).size,o.length);
   for(const x of o){
     assert.equal(x.consumedTokens,byTask.get(x.id)??0);
     assert.equal(x.completedAt,x.status==='completed'?last.get(x.id):null);
     assert.equal(x.onTime,x.completedAt!==null&&x.completedAt<=x.deadline);
     if(x.rejected)assert.equal(x.status,'failed');
     if(x.status==='completed')assert(x.consumedTokens>=x.tokens);
   }
   assert.equal(m.permanentlyFailedTasks,failed);
   assert.equal(m.rejectedOutputs,o.filter(x=>x.rejected).length);
   assert.equal(m.deferredTasks,o.filter(x=>x.status==='deferred').length);
   assert.equal(m.completedTasks+failed+m.deferredTasks,o.length);
   assert.equal(sum(o,'consumedTokens'),m.consumedTokens);
   assert.equal(m.completionRate,completed.length/o.length);
   assert.deepEqual(r.schedule,again.schedule);
   assert.deepEqual(r.objective,again.objective);
   const loss=Object.values(r.objective.weighted).reduce((x,y)=>x+y,0)/Object.values(r.objective.weights).reduce((x,y)=>x+y,0);
   assert(Math.abs(loss-r.objective.total)<1e-10);
   const elapsed=completed.reduce((s,x)=>s+x.completedAt-x.arrivalTime,0);
   data.push({objective:r.objective.total,rate:m.completionRate,meanDelay:elapsed/completed.length,unfinishedTokens:sum(o.filter(x=>x.status==='deferred'),'remainingTokens'),group,seed,algorithm,requests:o.length,requestedTokens:sum(o,'tokens'),completed:completed.length,completedTokens:sum(completed,'tokens'),misses:m.deadlineViolations,onTime:onTime.length,rejections:o.filter(x=>x.rejected).length,failed,unfinished:o.length-completed.length-failed,noncompleted:o.length-completed.length,consumed:m.consumedTokens,available,used,overflow,utilization:used/available,bill:m.totalEstimatedCost,matchFCFS:eq(base),matchEDF:edf?eq(edf):null,hash});
  }
 }
}
console.log(JSON.stringify({workload,weights,pcads:pcadsWeightsFromObjective(weights),events,data,cases,traces}));
