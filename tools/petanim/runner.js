// One bounded request per clip; V8 and the browser run identical code.
"use strict";
const {createInterface} = require("node:readline");
const solver = require("./solver.js");
const lines = createInterface({input:process.stdin, crlfDelay:Infinity});
lines.on("line", line => {
  try {
    const data = JSON.parse(line);
    if (!data.clips.length) solver.validate(data.presets);
    const result = data.clips.map(clip => solver.solve(data,clip,data.presets));
    process.stdout.write(JSON.stringify(result)+"\n");
  } catch (err) {
    process.stdout.write(JSON.stringify({error:err.message})+"\n");
  }
});
