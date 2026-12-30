// Master D1 live scheduler CLI. Pacing is for reading, separate from simulation.
import {readFileSync} from 'node:fs';
import {setTimeout as sleep} from 'node:timers/promises';
import assert from 'node:assert/strict';
const t=performance.now();
const at=async s=>{if(!process.argv.includes('--quick'))await sleep(Math.max(0,s*1000-(performance.now()-t)))};
const prompt=(...lines)=>console.log(lines.join('\n'));
prompt('Can a smaller bill hide missed deadlines?','Prepaid tokens expire each hour. Extra tokens cost more.');
const plan=JSON.parse(readFileSync('design.json','utf8')),c=plan.holdout;
await at(5);
prompt('Holdout  /  '+plan.holdoutSeeds.length+' seeds  /  '+c.taskCount+' tasks per seed',
  c.totalCapacity.toLocaleString('en-US')+' prepaid tokens  /  $'+c.overflowPricePerMillion+' per million extra');
await at(10);
prompt('Back-loaded arrivals. Compare same tasks and retry rules.','Running FCFS, earliest deadline (EDF) and PCADS ...');
const original=console.log;
let output;
console.log=x=>{output=JSON.parse(x)};
process.argv.push('--holdout');
await import('./validate.mjs');
console.log=original;
const d=output.data;
assert.equal(d.length,plan.holdoutSeeds.length*3);
const stats={};
for(const policy of ['fcfs','edf','pcads']){
 const rows=d.filter(x=>x.algorithm===policy);
 const avg=key=>rows.reduce((s,x)=>s+x[key],0)/rows.length;
 stats[policy]=[avg('bill'),avg('completed'),avg('misses'),avg('objective')];
}
await at(16);
prompt('Paired means  /  '+d.length+' runs checked twice',
       'Policy      Bill ($)     Finished     Misses     Objective');
for(const [idx,key] of ['fcfs','edf','pcads'].entries()){
 await at(18+idx*3);
 const [bill,done,miss,loss]=stats[key];
 prompt(key.toUpperCase().padEnd(8)+bill.toFixed(4).padStart(12)+done.toFixed(2).padStart(13)+miss.toFixed(2).padStart(11)+loss.toFixed(5).padStart(14));
}
const delta=stats.pcads.map((x,i)=>x-stats.edf[i]);
const sign=(x,k)=>(x>0?'+':'')+x.toFixed(k);
await at(30);
prompt('PCADS minus EDF  /  '+sign(delta[0],4)+' USD per workload',
       sign(delta[1],2)+' completions  /  '+sign(delta[2],2)+' deadline violations');
await at(38);
const matched=d.filter(x=>x.algorithm==='pcads'&&x.matchEDF).length;
prompt('Strict PCADS / EDF service matches   '+matched+' of '+plan.holdoutSeeds.length,
       'A miss includes any task that never finished.');
await at(46);
prompt('Check which tasks finish before claiming savings.',
       'Lower objective is better under these chosen weights.');
await at(56);
