// Appended to the session reader on the SSH host. Emit a heartbeat even while
// idle so disconnection closes the pipe and retires this in-memory process.
process.stdout.on('error', () => process.exit(0))
let previousReading
let lastSent = 0
function sendReading() {
  let message
  try {
    message = {...sample(target.id)}
    delete message.name
    if (message.model && !/^[a-zA-Z0-9_.-]{1,96}$/.test(message.model)) delete message.model
  } catch {
    closeDatabases()
    message = {state: 'sshUnavailable'}
  }
  const json = JSON.stringify(message)
  if (json !== previousReading || Date.now() - lastSent >= 5000) {
    process.stdout.write('hud:' + json + '\n')
    lastSent = Date.now()
    previousReading = json
  }
}
sendReading()
if (!target.once) setInterval(sendReading, 1000)
