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
for(const [group,mod,count] of [['standard',{},30],['half',{totalCapacity:800000},3],['double',{totalCapacity:3200000},3]]){
 for(let i=0;i<count;i++){
  const seed=20260417+i,c={...workload,...mod,seed};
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
   data.push({group,seed,algorithm,requests:o.length,requestedTokens:sum(o,'tokens'),completed:completed.length,completedTokens:sum(completed,'tokens'),misses:m.deadlineViolations,onTime:onTime.length,rejections:o.filter(x=>x.rejected).length,failed,unfinished:o.length-completed.length-failed,noncompleted:o.length-completed.length,consumed:m.consumedTokens,available,used,overflow,utilization:used/available,bill:m.totalEstimatedCost,matchFCFS:eq(base),matchEDF:edf?eq(edf):null,hash});
  }
 }
}
console.log(JSON.stringify({workload,weights,pcads:pcadsWeightsFromObjective(weights),events,data,cases,traces}));

