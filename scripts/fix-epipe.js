process.stdout.on('error', function(err) {
  if (err.code === 'EPIPE') { process.exit(0); }
});
process.stderr.on('error', function(err) {
  if (err.code === 'EPIPE') { process.exit(0); }
});
