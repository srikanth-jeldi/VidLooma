import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import test from 'node:test';
import { runInNewContext, Script } from 'node:vm';

const script = await readFile(new URL('../watch-flow.js', import.meta.url), 'utf8');
const html = await readFile(new URL('../index.html', import.meta.url), 'utf8');
new Script(html.replace('/* watch-flow */', () => script).split('<script>')[1].split('</script>')[0]);
const create = runInNewContext(script + '\ncreateWatchTimeline');
function viewer(free = true) {
  const actions = [];
  const flow = create({
    open() { actions.push('open'); },
    wait(seconds) { actions.push(Math.ceil(seconds)); },
    play() { actions.push('play'); },
    replay() { actions.push('replay'); },
    showBreak(slot) { actions.push(slot); },
    progress() {},
    closeBreak() { actions.push('close'); },
  });
  flow.setPolicy(free);
  return { actions, flow };
}

test('free viewer must wait ten seconds, click once and finish each break', () => {
  const { flow, actions } = viewer();
  flow.open();
  for (let i = 0; i < 10; i++) flow.tick(1);
  assert.deepEqual(actions, [10,9,8,7,6,5,4,3,2,1,0]);
  flow.open();
  flow.open();
  flow.tick(5);
  assert.equal(flow.phase, 'pre');
  flow.tick(1);
  flow.tick(300); // Wall time alone does not trigger a break.
  flow.watch(89.9);
  assert.equal(flow.phase, 'playing');
  flow.watch(0.2);
  assert.equal(flow.phase, 'mid');
  flow.tick(6);
  flow.watch(200);
  flow.end();
  flow.tick(6);
  flow.end();
  flow.watch(100);
  flow.skip();
  assert.deepEqual(actions.slice(11), ['open','pre','close','play','mid','close','play','post','close','replay']);
});

test('short videos run one pre-roll and one post-roll only, skip is idempotent', () => {
  const { flow, actions } = viewer();
  flow.tick(11);
  flow.open();
  flow.skip();
  flow.skip();
  flow.watch(5);
  flow.end();
  flow.skip();
  assert.deepEqual(actions.slice(2), ['open','pre','close','play','post','close','replay']);
});

test('a verified subscriber or unavailable entitlement service sees immediate playback without breaks', () => {
  const { flow, actions } = viewer(false);
  flow.open();
  flow.watch(180);
  flow.end();
  assert.deepEqual(actions, [0, 'open', 'play', 'replay']);
});

test('backgrounding pauses a countdown and an ad, rechecking Premium cancels the ad', () => {
  const { flow, actions } = viewer();
  flow.tick(2);
  flow.suspend();
  flow.tick(100);
  flow.open();
  flow.setPolicy(true);
  flow.tick(8);
  flow.open();
  flow.tick(2);
  flow.suspend();
  flow.tick(60);
  assert.equal(flow.phase, 'pre');
  flow.setPolicy(false);
  flow.watch(120);
  flow.end();
  assert.deepEqual(actions, [10,8,8,0,'open','pre','close','play','replay']);
});

test('new Premium access during the wait or a mid-roll always returns to playback', () => {
  const a = viewer();
  a.flow.setPolicy(false);
  a.flow.open();
  assert.deepEqual(a.actions, [10,0,'open','play']);
  const b = viewer();
  b.flow.tick(10);
  b.flow.open();
  b.flow.skip();
  b.flow.watch(91);
  b.flow.setPolicy(false);
  b.flow.end();
  assert.deepEqual(b.actions.slice(-4), ['mid', 'close', 'play', 'replay']);
});
