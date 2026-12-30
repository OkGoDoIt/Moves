// Start the app with a disposable database before running node --test boards.test.mjs.
import { test } from 'node:test'
import assert from 'node:assert/strict'
import { randomUUID } from 'node:crypto'

const root = process.env.MOVES_TEST_URL || 'http://127.0.0.1:5184'
test('a shared view is read-only and an invite never grants control over someone else', async () => {
  const board = randomUUID(), owner = randomUUID(), friend = randomUUID(), viewer = randomUUID()
  async function send(action, user, payload = {}, status = 200) {
    const headers = {'Content-Type': 'application/json'}
    if (user) headers.Authorization = 'Bearer ' + user
    const response = await fetch(root + '/api/boards/' + action, {
      method:'POST', headers, body:JSON.stringify({board, ...payload})
    })
    assert.equal(response.status, status, action)
    assert.equal(response.headers.get('cache-control'), 'no-store')
    if (status === 200) return response.json()
  }
  const activity = 'Walking'
  const created = await send('create', owner, {activity})
  const {month,invite} = created
  assert.ok(invite)
  assert.deepEqual(created.rows, [])
  const score = {name:'Lee',activity,month,tenthsKm:123}
  await send('post', viewer, score, 403)
  await send('post', null, {...score,invite}, 401)
  await send('post', friend, {...score,invite,latitude:48}, 400)
  await send('post', friend, {...score,invite,month:202001}, 409)
  await send('post', friend, {...score,invite,activity:'Running'}, 409)
  await send('post', friend, {...score,invite,tenthsKm:-1}, 400)
  const first = await send('post', friend, {...score,invite})
  assert.equal(first.invite,null)
  assert.equal(first.rows[0].mine,true)
  await send('post', owner, {...score,name:'LEE'}, 409)
  await send('post', owner, {...score,name:'Sam'})
  const updated = await send('post', friend, {...score,invite,tenthsKm:124})
  assert.deepEqual(updated.rows.map(r=>r.tenthsKm), [124,123])
  const publicView = await send('view', null)
  assert.equal(publicView.invite, null)
  assert.equal(publicView.canPost, false)
  assert.deepEqual(publicView.rows[0], {name:'Lee',tenthsKm:124,mine:false})
  assert.equal((await send('remove', viewer)).rows.length,2)
  assert.equal((await send('remove', friend)).rows[0].name,'Sam')
  await send('close', friend, {invite},403)
  await send('close', owner,{},204)
  await send('view', null,{},404)
})
