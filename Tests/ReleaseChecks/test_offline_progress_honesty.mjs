export function checkOfflineUX(s) {
 const ok=(x,m)=>{if(!x)throw Error(m)};
 const prompt=s.split("    func prompt(",2)[1].split("    private struct CheckFixture",1)[0];
 const cancel=s.split("    func cancel()",2)[1].split("    func memoryWarning()",1)[0];
 ok(prompt.includes("modelReplyPhase = .working"),"offline model work lacks its own status");
 ok(prompt.indexOf("modelReplyPhase = .working")>prompt.indexOf("guard hasModel else"),"don't label model-free tools as model work");
 ok(prompt.includes("modelReplyPhase = nil")&&prompt.indexOf("modelReplyPhase = nil")<prompt.indexOf("busy = false; task = nil"),"clear status only on unwind");
 ok(cancel.includes("modelReplyPhase = .stopping")&&cancel.includes("task.cancel()"),"Stop must request cancellation and show pending");
 ok(!cancel.includes("busy = false")&&!cancel.includes("Stopped."),"do not claim Stop finished before the task returns");
 ok(prompt.includes('if Task.isCancelled { status = "Stopped." }'),"cancelled load error must not overwrite Stop result");
 ok(s.includes('ProgressView(state.modelReplyPhase?.label ?? "Generating on this iPhone")'),"ordinary progress describes the offline model");
 ok(s.includes('Text(state.modelReplyPhase?.label ?? (state.hasModel || !state.entries.isEmpty ? state.status :'),"temporary progress describes the offline model");
 ok(s.includes('Loading or running the offline model…'),"no false first-token claim");
 ok(s.includes('Waiting for the current model step.'),"explain blocking step");
}
import {readFileSync} from "node:fs";
checkOfflineUX(readFileSync(process.argv[2],"utf8"));
console.log("PASS exact offline progress and pending cancellation source contract");
