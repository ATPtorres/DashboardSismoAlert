import test from 'node:test';
import assert from 'node:assert/strict';
import {startDeadlineCountdown} from '../web/src/domain/countdown.js';

function fakeClock() {
  let time=0,nextId=0;
  const timers=new Map();
  const history=[];
  return {
    now:()=>time,
    schedule:(callback,delay)=>{const id=++nextId,entry={callback,at:time+delay};timers.set(id,entry);history.push(entry);return id;},
    cancel:id=>timers.delete(id),
    setTime:value=>{time=value;},
    firstCallback:()=>history[0]?.callback,
    firstPendingCallback:()=>[...timers.values()][0]?.callback,
    fireNext:()=>{const [id,timer]=[...timers].sort((a,b)=>a[1].at-b[1].at)[0]??[];if(timer){timers.delete(id);timer.callback();}},
    advanceTo:value=>{
      while(true){const next=[...timers].sort((a,b)=>a[1].at-b[1].at)[0];if(!next||next[1].at>value)break;time=next[1].at;timers.delete(next[0]);next[1].callback();}
      time=value;
    },
  };
}

test('deadline does not expire early and expires exactly at the full duration',()=>{
  const clock=fakeClock();let expirations=0;
  startDeadlineCountdown({seconds:10,now:clock.now,schedule:clock.schedule,cancelSchedule:clock.cancel,onExpire:()=>expirations++});
  clock.advanceTo(9999);assert.equal(expirations,0);
  clock.advanceTo(10000);assert.equal(expirations,1);
});

test('a delayed background tick checks the absolute deadline instead of counting ticks',()=>{
  const clock=fakeClock();let expirations=0;
  startDeadlineCountdown({seconds:10,now:clock.now,schedule:clock.schedule,cancelSchedule:clock.cancel,onExpire:()=>expirations++});
  clock.setTime(9999);clock.fireNext();assert.equal(expirations,0);
  clock.setTime(13000);clock.fireNext();assert.equal(expirations,1);
});

test('cancel, close and duplicate callbacks cannot activate after the deadline',()=>{
  const clock=fakeClock();let expirations=0;
  const countdown=startDeadlineCountdown({seconds:10,now:clock.now,schedule:clock.schedule,cancelSchedule:clock.cancel,onExpire:()=>expirations++});
  const queuedCallback=clock.firstCallback();
  countdown.cancel();clock.setTime(15000);queuedCallback();assert.equal(expirations,0);
  const completed=startDeadlineCountdown({seconds:1,now:clock.now,schedule:clock.schedule,cancelSchedule:clock.cancel,onExpire:()=>expirations++});
  const duplicateCallback=clock.firstPendingCallback();clock.advanceTo(16000);assert.equal(expirations,1);
  duplicateCallback();completed.cancel();assert.equal(expirations,1);
});
