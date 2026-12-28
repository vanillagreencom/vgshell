#!/usr/bin/env node
// Real package-owner execution on a PTY. Paru's stub supplies the aur-fetch
// 0.11.3 make_view shape; all package, privilege and agent commands are stubs.
"use strict";
const assert=require("node:assert/strict"),fs=require("node:fs"),os=require("node:os"),path=require("node:path"),cp=require("node:child_process");
const {create}=require("./world.js");
const {load}=require("../../../bin/lib/qml-library.js");
const judge=load(path.resolve(__dirname,"../../../shell/Core/PackageReview.js"));
const scratch=fs.mkdtempSync(path.join(os.tmpdir(),"package-review-runtime-"));
const q=value=>"'"+value.replaceAll("'","'\\''")+"'";
function tty(world,args,env={}){
 const command=[process.execPath,world.owner,...args].map(q).join(" ");
 return cp.spawnSync("/usr/bin/script",["-qec",command,"/dev/null"],{env:{...world.env,...env,SHELL:"/usr/bin/bash"},encoding:"utf8",timeout:60000});
}
const write=(world,file,value)=>fs.writeFileSync(path.join(world.root,file),typeof value==="string"?value:JSON.stringify(value));
const agents=world=>world.calls().filter(call=>call.kind==="agent");
const builds=world=>world.calls().filter(call=>call.kind==="mutation"&&call.name==="paru");
const offers=world=>world.calls().filter(call=>call.kind==="offer");
// The keyed lines Updates reads from a step (pipeline.sh _updates_review_of).
const keyed=(result,key)=>judge.transcriptLines(result.stdout).filter(line=>line.startsWith("vgshell: "+key+": "));
try{
 // An Update runs the check first, then review-run. The check, as the
 // shell's start does, makes <runtime>/vgshell with the caller's umask; under
 // umask 002, as Fedora gives a user with a private group, it is
 // group-writable. An older check also left updates/ under it. The owner
 // repairs both in place and keeps their runs. test-updates-check.sh holds
 // the check's own side: it makes no updates/ and keeps its lock beside it.
 function updatesRoot(folder,owner=path.resolve(__dirname,"../../../bin/vgshell-pkg")){
  const world=create(path.join(scratch,folder)),bin=path.join(world.root,"check-bin");
  fs.mkdirSync(path.join(bin,"lib"),{recursive:true});
  for(const file of ["qml-library.js","judge-files.js","owned-group.py"])fs.symlinkSync(path.resolve(__dirname,"../../../bin/lib",file),path.join(bin,"lib",file));
  fs.mkdirSync(path.join(world.root,"shell/Commons"),{recursive:true});
  fs.symlinkSync(path.resolve(__dirname,"../../../shell/Commons/PageReference.js"),path.join(world.root,"shell/Commons/PageReference.js"));
  const probe=path.join(bin,"vgshell");
  fs.writeFileSync(probe,String.raw`#!/usr/bin/bash
case "$*" in
"pkg check --stream") printf '%s\n' '{"kind":"start","sources":[]}' ;;
"self status --json --aur-result") printf '%s\n' '{"version":"0.1.0","method":"checkout","package":null,"current":"0.1.0","latest":"0.1.0","behind":false,"step":"none","reason":null,"error":null}' ;;
"plugin outdated --json"|"theme outdated --json") printf '%s\n' '[]' ;;
*) exit 2 ;;
esac
`,{mode:0o755});
  const parent=path.join(world.env.XDG_RUNTIME_DIR,"vgshell"),updates=path.join(parent,"updates");
  const result=cp.spawnSync("/usr/bin/bash",["-c",'umask 002 && exec /usr/bin/bash "$0" "$@"',path.resolve(__dirname,"../../../shell/plugins/vgs.updates/bin/check"),"--vgshell",probe],{env:{...world.env,PATH:world.env.PATH+":/usr/bin:/bin"},encoding:"utf8",timeout:30000});
  assert.equal(result.status,0,"updates check: "+result.stderr);
  assert.equal(fs.statSync(parent).mode&0o777,0o775,"updates check: umask 002 leaves the runtime folder group-writable");
  let run=cp.spawnSync(process.execPath,[owner,"review-run"],{env:world.env,encoding:"utf8",timeout:30000});
  assert.equal(run.status,0,"updates review: admitted after check: "+run.stderr);
  assert.equal(fs.statSync(parent).mode&0o777,0o755,"updates review: repairs the runtime folder in place");
  fs.rmSync(updates,{recursive:true});
  fs.mkdirSync(updates,{mode:0o755});
  fs.chmodSync(updates,0o755);
  fs.writeFileSync(path.join(updates,"retained"),"prior run");
  for(const mode of [0o755,0o555,0o000]){
   fs.chmodSync(updates,mode);
   run=cp.spawnSync(process.execPath,[owner,"review-run"],{env:world.env,encoding:"utf8",timeout:30000});
   assert.equal(run.status,0,"updates review: admitted over an older updates folder: "+run.stderr);
   assert.equal(fs.statSync(updates).mode&0o777,0o700,"updates review: repairs owned directory in place");
   assert.equal(fs.readFileSync(path.join(updates,"retained"),"utf8"),"prior run","updates review: preserves prior runs");
   assert.equal(path.dirname(run.stdout.trim()),updates,"updates review: uses the owned root");
  }
 }
 updatesRoot("updates-root");
 // Ownership metadata is injected only in this child. The caller has no
 // permission to chown a real directory to another user's identity. A link,
 // to updates/ or in place of <runtime>/vgshell, is refused before any
 // chmod could reach the folder it names. The target is 0775, a mode either
 // repair would change through the link.
 function unsafeUpdatesRoot(kind,folder="updates-refuse-"+kind,owner=path.resolve(__dirname,"../../../bin/vgshell-pkg")){
  const world=create(path.join(scratch,folder)),parent=path.join(world.env.XDG_RUNTIME_DIR,"vgshell"),updates=path.join(parent,"updates");
  const target=path.join(world.root,"link-target");
  fs.mkdirSync(target);fs.chmodSync(target,0o775);
  if(kind==="parent-link")fs.symlinkSync(target,parent);
  else fs.mkdirSync(parent,{mode:0o700});
  if(kind==="link")fs.symlinkSync(target,updates);
  else if(kind==="file")fs.writeFileSync(updates,"");
  else if(kind!=="parent-link")fs.mkdirSync(updates,{mode:0o700});
  const code='const fs=require("node:fs"),[owner,dir,kind]=process.argv.slice(1);if(kind==="foreign"){const stat=fs.lstatSync;fs.lstatSync=function(file,...args){const value=stat.call(this,file,...args);if(file===dir)value.uid=process.getuid()+1;return value;};}require(owner).createRun();';
  const result=cp.spawnSync(process.execPath,["-e",code,path.resolve(path.dirname(owner),"lib/pkg-review.js"),updates,kind],{env:world.env,encoding:"utf8",timeout:30000});
  assert.notEqual(result.status,0,kind+": unsafe updates root refused");
  assert.match(result.stderr,/review=directory-unsafe/,kind+": directory refusal");
  assert.equal(fs.statSync(target).mode&0o777,0o775,kind+": the linked folder keeps its mode");
 }
 for(const kind of ["link","parent-link","foreign","file"])unsafeUpdatesRoot(kind);
 // The TUI exports the pid of its active password session. Use this test's
 // own live pid for the refusal and pin the run directory's time so even
 // creating and removing a transient snapshot is observable.
 {
  const world=create(path.join(scratch,"review-refused"),{choices:[]});
  const allocation=cp.spawnSync(process.execPath,[world.owner,"review-run"],{env:world.env,encoding:"utf8",timeout:30000});
  assert.equal(allocation.status,0,"review refusal allocates the run: "+allocation.stderr);
  const run=allocation.stdout.trim(),view=path.join(world.protectedRoot,"view");
  fs.mkdirSync(view,{mode:0o700});
  fs.utimesSync(run,1,1);
  const priorMtime=fs.statSync(run).mtimeMs;
  const result=tty(world,["review-files","--run",run,"--config",world.config,"--",view],{VGS_TUI_SUDO_SESSION:String(process.pid)});
  assert.equal(result.status,1,"review refusal: exits with the refusal status");
  // The PTY can write CRLF. Keep the line ending in the comparison so an
  // extra blank line also fails the assertion.
  assert.equal(result.stdout.replace(/\r\n/g,"\n"),"vgshell: refused: review=active-password-session\n","review refusal: emits only its key");
  assert.deepEqual(fs.readdirSync(run),[],"review refusal: leaves no outcome or snapshot");
  assert.equal(fs.statSync(run).mtimeMs,priorMtime,"review refusal: creates no transient run entry");
  assert.deepEqual(world.calls(),[],"review refusal: reaches no stand-in");
 }
 // Each entry point reaches the same file-manager operation. The picker and
 // requirement notice themselves route to these same public owner verbs.
 for(const [name,args] of [
  ["terminal",["run","install","--manager","aur","widget"]],
  ["picker",["install","--manager","aur","widget"]],
  ["notice",["run","update","--manager","aur","widget","--install","dependency"]],
  ["upgrade",["run","upgrade","--manager","aur"]]
 ]){
  const world=create(path.join(scratch,name),{choices:["Review"]});
  const result=tty(world,args);
  assert.equal(result.status,0,name+": "+result.stdout+result.stderr);
  assert.equal(agents(world).length,1,name+": one agent review");
  assert.equal(world.calls().filter(call=>call.kind==="file-manager").length,1,name+": helper-owned view");
  assert.equal(builds(world).length,1,name+": reviewed build");
  const build=builds(world)[0];
  assert.ok(build.args.includes("--review")&&build.args.includes("--nosudoloop")&&!build.args.includes("--skipreview"),name);
  const snapshot=path.join(world.root,"agent-evidence/0/build");
  const base=fs.readdirSync(snapshot)[0],files=fs.readdirSync(path.join(snapshot,base));
  assert.ok(files.includes("PKGBUILD")&&files.includes(".SRCINFO"),name+": tracked recipe files");
  assert.ok(!files.includes("src")&&!files.includes("pkg")&&!files.some(file=>file.endsWith(".pkg.tar.zst")),name+": build output excluded");
  const before=world.calls().findIndex(call=>call.kind==="agent"),after=world.calls().findIndex(call=>call.kind==="mutation");
  assert.ok(before>=0&&after>before,name+": helper builds after review");
  for(const [command,drop] of [["sudo","-k"],["pkcheck","--revoke-temp"]]){
   const dropped=world.calls().findIndex(call=>call.kind==="credential"&&call.name===command&&call.args[0]===drop);
   assert.ok(dropped>=0&&dropped<before,name+": "+command+" "+drop+" goes before the agent starts");
  }
  assert.ok(!world.calls().some(call=>call.name==="doas"),name+": doas persist needs no drop");
 }
 // A saved decline and VGS-only full build order bypass the hook, on the
 // upgrade route and on the VGS rebuild route pipeline.sh runs. A newly
 // added third-party dependency restores it even for a VGS target. A hook
 // that asks anyway gets "Install without review", so its question reaches
 // the counts. OWNER, when given, is a control's copy of bin/vgshell-pkg.
 const upgrade=["run","upgrade","--manager","aur"];
 const publisherReinstall=["publisher-reinstall",{agent:"claude",command:""},"AUR TARGET vgshell-git vgshell-git",0,["run","reinstall","--manager","aur","vgshell-git"]];
 function bypass([name,settings,order,expected,args],folder=name,owner=undefined){
  const world=create(path.join(scratch,folder),{settings,choices:expected?["Review"]:["Install without review"]});
  if(owner!==undefined)world.owner=owner;
  write(world,"dependency-world.json",{pending:["vgshell-git"],...(order?{buildOrder:{upgrade:order,"vgshell-git":order}}:{})});
  write(world,"hook-world.json",{packages:[{base:"vgshell-git"},{base:"dependency"}]});
  const result=tty(world,args);
  assert.equal(result.status,0,name+": "+result.stdout+result.stderr);
  assert.equal(agents(world).length,expected,name+": agent count");
  assert.equal(offers(world).length,expected?1:0,name+": review questions");
  assert.equal(builds(world)[0].args.includes("--skipreview"),expected===0,name+": helper review choice");
 }
 for(const row of [
  ["saved",{enabled:false,agent:"claude",command:""},null,0,upgrade],
  ["publisher",{agent:"claude",command:""},"AUR TARGET vgshell-git vgshell-git",0,upgrade],
  publisherReinstall,
  ["publisher-dependency",{agent:"claude",command:""},"AUR TARGET vgshell-git vgshell-git\nAUR DEP dependency dependency",1,upgrade]
 ])bypass(row);
 // paru --gendb follows a successful build; a built devel base it leaves
 // untracked, or an error it prints, is a result line, never a failed
 // install. OWNER, when given, is a control's copy of bin/vgshell-pkg.
 const develError=["devel-error",[],true];
 const develCurrent=["devel-paru-2.2.0",[],false,{url:"https://github.com/vanillagreencom/vgshell.git",branch:"main",commit:"a951440bc274aa8e3121cd95fdaf581071cca879"}];
 function devel([name,untracked,error,ref,expected=untracked.length],folder=name,owner=undefined){
  const world=create(path.join(scratch,folder),{settings:{agent:"claude",command:""},choices:[]}),order="AUR TARGET vgshell-git vgshell-git";
  if(owner!==undefined)world.owner=owner;
  write(world,"dependency-world.json",{pending:["vgshell-git"],buildOrder:{upgrade:order,"vgshell-git":order}});
  write(world,"devel-world.json",{untracked,error,ref});
  const result=tty(world,["run","upgrade","--manager","aur"]);
  assert.equal(result.status,0,name+": "+result.stdout+result.stderr);
  assert.equal(world.calls().filter(call=>call.kind==="devel-completion").length,1,name+": tracking repair after the build");
  assert.deepEqual(keyed(result,"package-result").filter(line=>line.includes("vgshell-git")).length,expected,name+": untracked devel base result");
  if(!error&&expected===0)assert.equal(keyed(result,"package-result").length,0,name+": tracked base prints no result line");
  if(error)assert.equal(keyed(result,"package-result").length,1,name+": the tracking error is one result line");
 }
 for(const row of [["devel-tracked",[],false],develCurrent,["devel-untracked",["vgshell-git"],false],
  ["devel-empty-url",[],false,{url:"",commit:"new-vgs-commit"},1],["devel-empty-commit",[],false,{url:"https://example.org/vgs.git",commit:""},1],
  ["devel-no-url",[],false,{commit:"new-vgs-commit"},1],["devel-no-commit",[],false,{url:"https://example.org/vgs.git"},1],develError])devel(row);
 // paru asks its two questions once around the one review. A Skip records
 // the flagged base and its pending transitive dependents, a VGS-published
 // one included, and paru builds the rest through the build guard, which
 // refuses each skipped base. A let-through makepkg that fails keeps its
 // failure beside the skip. The calls' guard and review launchers live in
 // the owner's store.
 const paruAsks=world=>world.calls().filter(call=>call.kind==="paru-ask").map(call=>call.question);
 const made=world=>world.calls().filter(call=>call.kind==="makepkg").map(call=>call.base).sort();
 // Array.from: keyed's array belongs to the judge's own context.
 const refusals=result=>Array.from(keyed(result,"review-build"),line=>/^vgshell: review-build: refused base=(\S+) cause=(.+)$/.exec(line)?.slice(1).join(" ")).sort();
 const refusedBases=result=>refusals(result).map(refusal=>refusal.split(" ")[0]);
 const skippedClosure=["bad","dependent","transitive","vgshell-git"];
 for(const [name,failing,status] of [["skip-one",null,0],["skip-beside-failure","broken",1]]){
  const world=create(path.join(scratch,name),{choices:["Review","@skip"]});
  const built=["clean",...(failing?[failing]:[])];
  write(world,"dependency-world.json",{pending:[...skippedClosure,...built],flag:"bad"});
  write(world,"hook-world.json",{packages:[{base:"bad"},{base:"dependent",depends:["bad>=1"]},{base:"transitive",depends:["dependent"]},{base:"vgshell-git",depends:["bad"]},...built.map(base=>({base}))]});
  if(failing)write(world,"build.json",{first:{status:0},makepkg:{[failing]:1}});
  const result=tty(world,["run","upgrade","--manager","aur"]);
  assert.equal(result.status,status,name+": "+result.stdout+result.stderr);
  assert.equal(agents(world).length,1,name+": one review");
  assert.equal(world.calls().filter(call=>call.kind==="helper-start").length,1,name+": one helper call");
  assert.deepEqual(paruAsks(world),["Proceed to review?","Accept changes?"],name+": each paru question once");
  assert.deepEqual(offers(world).map(call=>call.choice),["Review","Skip bad"],name+": each review question once");
  assert.deepEqual(refusals(result),skippedClosure.map(base=>base+" skipped"),name+": the guard refuses each skipped base");
  assert.deepEqual(made(world),[...built].sort(),name+": makepkg builds every other base");
  assert.deepEqual(world.calls().find(call=>call.kind==="paru-install").bases,["clean"],name+": paru installs what built");
  assert.equal(world.calls().filter(call=>call.kind==="devel-completion").length,status?0:1,name+": tracking repair follows a build the skip alone failed");
  const delivered=judge.transcriptLines(result.stdout).join(" ").replace(/\s+/g," ");
  const skippedSentences=[...delivered.matchAll(/Packages skipped after the review: ([^.]+)\./g)];
  assert.equal(skippedSentences.length,1,name+": skipped names are delivered once");
  assert.deepEqual(skippedSentences[0][1].split(/,\s*/).sort(),skippedClosure,name+": every skipped package is named");
  // One result line per flagged package names it and every dependent.
  const results=keyed(result,"package-result");
  assert.equal(results.length,1,name+": one skip result line");
  assert.ok(skippedClosure.every(pkg=>results[0].includes(pkg)),name+": the skip result names each skipped package");
  assert.equal(keyed(result,"package-review").length,0,name+": a partial skip is no review outcome");
  const call=world.calls().find(call=>call.kind==="helper-start");
  for(const option of ["--fm","--makepkg"]){
   const store=path.dirname(call.args[call.args.indexOf(option)+1]);
   assert.ok(store.startsWith(world.env.XDG_RUNTIME_DIR+"/vgshell/updates/"),name+": "+option+" launcher in runtime updates root");
   assert.ok(!store.startsWith("/tmp/")&&!store.startsWith(world.env.TMPDIR+"/"),name+": store outside temporary write roots");
   for(const agent of agents(world))assert.ok(!store.startsWith(agent.reviewDir+"/")&&!store.startsWith(agent.cwd+"/"),name+": store outside every agent working root");
  }
 }
 // A Skip of every named target skips the step, status 0, its sentence the
 // review's one result, though paru failed the refused build.
 {
  const world=create(path.join(scratch,"skip-all"),{choices:["Review","@skip"]});
  write(world,"dependency-world.json",{flag:"widget"});
  const result=tty(world,["run","install","--manager","aur","widget"]);
  assert.equal(result.status,0,"skip-all: "+result.stdout+result.stderr);
  assert.deepEqual(refusedBases(result),["widget"],"skip-all: the guard refuses the skipped target");
  assert.deepEqual(made(world),[],"skip-all: nothing is built");
  assert.equal(keyed(result,"package-review").length,1,"skip-all: the skip is the step's one review result");
  assert.equal(keyed(result,"package-result").length,0,"skip-all: no separate result line");
 }
 // Under paru's Chroot setting makechrootpkg runs a base's build files
 // before the guard is asked, so a Skip ends the AUR step: nothing is built,
 // paru asks Accept changes never, and the step's one review result names
 // the skipped package.
 {
  const world=create(path.join(scratch,"skip-chroot"),{choices:["Review","@skip"]});
  fs.appendFileSync(path.join(world.root,"config/paru/paru.conf"),"Chroot\n");
  write(world,"dependency-world.json",{pending:["bad","clean"],flag:"bad"});
  const result=tty(world,["run","upgrade","--manager","aur"]);
  assert.equal(result.status,1,"skip-chroot: "+result.stdout+result.stderr);
  assert.deepEqual(offers(world).map(call=>call.choice),["Review","Skip bad"],"skip-chroot: each review question once");
  assert.deepEqual(paruAsks(world),["Proceed to review?"],"skip-chroot: paru stops at the review");
  assert.equal(world.calls().filter(call=>call.kind==="paru-build").length,0,"skip-chroot: nothing is built");
  const reviewed=keyed(result,"package-review");
  assert.equal(reviewed.length,1,"skip-chroot: the stop is the step's one review result");
  assert.ok(reviewed[0].includes("bad"),"skip-chroot: the result names the skipped package");
 }
 // paru exits 1 beside a Skip for causes the guard never sees. The judge
 // reads the skip only from the local database holding every accepted
 // base's listed packages, so a failed install keeps its own cause, and
 // --nofailfast keeps paru.conf's FailFast from stopping the build at the
 // refused base.
 for(const [name,setup,status,installed] of [
  ["skip-install-fails",world=>write(world,"install-fails",""),1,[]],
  ["skip-failfast",world=>fs.appendFileSync(path.join(world.root,"config/paru/paru.conf"),"FailFast\n"),0,["clean"]]
 ]){
  const world=create(path.join(scratch,name),{choices:["Review","@skip"]});
  write(world,"dependency-world.json",{pending:["bad","clean"],flag:"bad"});
  write(world,"hook-world.json",{packages:[{base:"bad"},{base:"clean"}]});
  setup(world);
  const result=tty(world,["run","upgrade","--manager","aur"]);
  assert.equal(result.status,status,name+": "+result.stdout+result.stderr);
  assert.deepEqual(world.calls().find(call=>call.kind==="paru-install").bases,installed,name+": what paru installed");
  assert.equal(world.calls().filter(call=>call.kind==="devel-completion").length,status?0:1,name+": tracking repair only after an install");
  assert.equal(keyed(result,"package-result").filter(line=>line.includes("bad")).length,1,name+": the skip is still a result line");
 }
 // A Skip beside another base's failure of its own tests keeps the retry
 // without tests: the failure judge sets aside the refused base's lines.
 {
  const target="vgs-fixture-check-only",world=create(path.join(scratch,"skip-check-only"),{choices:["Review","@skip","Stop"]});
  write(world,"dependency-world.json",{pending:["bad",target],flag:"bad"});
  write(world,"hook-world.json",{packages:[{base:"bad"},{base:target,version:"1.0-1"}]});
  write(world,"build.json",{first:{status:0},makepkg:{[target]:{status:4,transcript:"makepkg-check-only"}}});
  const result=tty(world,["run","upgrade","--manager","aur"]);
  assert.equal(result.status,1,"skip-check-only: "+result.stdout+result.stderr);
  assert.ok(offers(world).some(call=>call.offered.includes("Retry without tests")),"skip-check-only: the retry without tests is offered");
  assert.equal(keyed(result,"package-result").filter(line=>line.includes("bad")).length,1,"skip-check-only: the skip is still a result line");
 }
 // A pending base that only skipped packages need is skipped too and named
 // on the skip's line; one a package left in also needs, or one the step
 // names, is built. A Skip of every target builds nothing and runs no
 // --gendb.
 {
  const world=create(path.join(scratch,"skip-own-dependency"),{choices:["Review","@skip"]});
  write(world,"dependency-world.json",{flag:"widget"});
  write(world,"hook-world.json",{packages:[{base:"libwidget"},{base:"widget",depends:["libwidget"]}]});
  const result=tty(world,["run","install","--manager","aur","widget"]);
  assert.equal(result.status,0,"skip-own-dependency: "+result.stdout+result.stderr);
  assert.deepEqual(refusals(result),["libwidget skipped","widget skipped"],"skip-own-dependency: the dependency is refused too");
  assert.deepEqual(made(world),[],"skip-own-dependency: nothing is built");
  assert.equal(world.calls().filter(call=>call.kind==="devel-completion").length,0,"skip-own-dependency: no tracking repair");
  const reviewed=keyed(result,"package-review");
  assert.ok(reviewed.length===1&&reviewed[0].includes("libwidget"),"skip-own-dependency: the result names the dependency");
 }
 {
  const world=create(path.join(scratch,"skip-shared-dependency"),{choices:["Review","@skip"]});
  write(world,"dependency-world.json",{pending:["bad","keep","libnamed"],flag:"bad"});
  write(world,"hook-world.json",{packages:[{base:"libonly"},{base:"libshared"},{base:"libnamed"},{base:"bad",depends:["libonly","libshared","libnamed"]},{base:"keep",depends:["libshared"]}]});
  const result=tty(world,["run","upgrade","--manager","aur"]);
  assert.equal(result.status,0,"skip-shared-dependency: "+result.stdout+result.stderr);
  assert.deepEqual(refusedBases(result),["bad","libonly"],"skip-shared-dependency: only the dependency the skip alone needs is refused");
  assert.deepEqual(made(world),["keep","libnamed","libshared"],"skip-shared-dependency: the shared and the named dependency are built");
  const results=keyed(result,"package-result");
  assert.ok(results.length===1&&results[0].includes("libonly")&&!results[0].includes("libshared"),"skip-shared-dependency: the line names the dependency it skipped");
 }
 // A base paru builds outside the review's view, as a PKGBUILD repository's,
 // is refused, and the step ends with that reason.
 {
  const world=create(path.join(scratch,"outside-review"),{choices:["Review"]});
  write(world,"dependency-world.json",{pending:["widget","repo-package"]});
  write(world,"hook-world.json",{packages:[{base:"widget"},{base:"repo-package",repo:true}]});
  const result=tty(world,["run","upgrade","--manager","aur"]);
  assert.equal(result.status,1,"outside-review: "+result.stdout+result.stderr);
  assert.deepEqual(refusals(result),["repo-package outside-review"],"outside-review: the guard refuses the base");
  const reviewed=keyed(result,"package-review");
  assert.ok(reviewed.length===1&&reviewed[0].includes("repo-package"),"outside-review: the step's result names the base");
 }
 // An unreadable Chroot setting stops a Skip as Chroot does, with the
 // adapter's refusal key on the diagnostic line.
 {
  const world=create(path.join(scratch,"skip-chroot-unread"),{choices:["Review","@skip"]});
  const conf=path.join(world.root,"config/paru/paru.conf");
  fs.rmSync(conf);fs.mkdirSync(conf);
  write(world,"dependency-world.json",{pending:["bad","clean"],flag:"bad"});
  const result=tty(world,["run","upgrade","--manager","aur","--config",world.config]);
  assert.equal(result.status,1,"skip-chroot-unread: "+result.stdout+result.stderr);
  assert.equal(world.calls().filter(call=>call.kind==="paru-build").length,0,"skip-chroot-unread: nothing is built");
  assert.ok(keyed(result,"review-diagnostic").some(line=>line.startsWith("vgshell: review-diagnostic: chroot=unread pacman-config=paru-unreadable")),"skip-chroot-unread: the adapter's refusal key");
 }
 // A base whose tree changed after its review has no decision, so the
 // guard refuses it and the build fails as a build.
 {
  const world=create(path.join(scratch,"tree-changed"),{choices:["Review"]});
  write(world,"change-tree-after-review","widget");
  const result=tty(world,["run","install","--manager","aur","widget"]);
  assert.equal(result.status,1,"tree-changed: "+result.stdout+result.stderr);
  assert.deepEqual(paruAsks(world),["Proceed to review?","Accept changes?"],"tree-changed: each paru question once");
  assert.deepEqual(refusals(result),["widget not-reviewed"],"tree-changed: the guard refuses the changed tree");
  assert.deepEqual(made(world),[],"tree-changed: nothing is built");
 }
 // Agent failures choose the other installed agent first, and never offer
 // an agent this review already tried. Each failure is one sentence that
 // names the agent, its account and the next step; what the agent said is
 // in a block of its own above it, masked. Skipping the AUR skips the
 // step, status 0, as a Skip of every named package does. A missing agent
 // or account is never started, and a signal during the agent cancels the
 // step with no further question. OWNER, when given, is a control's copy
 // of bin/vgshell-pkg.
 const otherAgent=["other-agent","agent-failed-once",["Review","@selected"],2,2,0,1,{}];
 const allFailed=["all-failed","agent-fails-all",["Review","@selected","Skip AUR packages"],2,3,0,0,{}];
 const accountRow=["account",null,["Review"],1,1,0,1,{}];
 const defaultRow=["saved-default",null,["Review"],1,1,0,1,{}];
 const automaticRow=["automatic-provider",null,["Review"],1,1,0,1,{}];
 const noVerdict=["no-verdict","agent-no-verdict",["Review","Skip AUR packages"],1,2,0,0,{}];
 // command.js's agent-failed-once output, and that line as failureLines
 // masks a URL's user and password and a token (failure-test.js rows).
 const agentLine="agent limit https://user:secret@example.org/ ghp_12345678901234567890",shownLine="agent limit https://\u2026@example.org/ \u2026";
 // The sentences Updates puts on its result list (pipeline.sh
 // _updates_review_of reads the package-review line) and the offer shows.
 const unrun=(agent,folder)=>agent+" could not run on the account in "+folder+". Sign in to it, or choose another account in the review settings.";
 const unanswered=(agent,folder)=>agent+" ran on the account in "+folder+" but gave no verdict VGS can use. Choose another account or agent in the review settings.";
 const skipped=" You chose to skip the AUR packages.";
 // Each harness's account variable an agent starts with: VARIABLE set to
 // FOLDER under the world's home, every other one unset; with no VARIABLE,
 // every one unset, as a harness's default folder starts.
 const accountsWith=(world,variable,folder)=>({CLAUDE_CONFIG_DIR:null,CODEX_HOME:null,COPILOT_HOME:null,PI_CODING_AGENT_DIR:null,...(variable?{[variable]:path.join(world.env.HOME,folder)}:{})});
 // The credentials the account, saved-default and automatic-provider rows'
 // terminal carries, as an agent-runtime session or a shell with Jarvis's
 // key exports them, beside a Bedrock user's provider switch.
 const credentials={CLAUDE_CODE_USE_BEDROCK:"1",ANTHROPIC_API_KEY:"sk-ant-fixture",CLAUDE_CODE_OAUTH_TOKEN:"fixture-token",VGS_TEST_UNRELATED:"kept"};
 // What reached a chosen folder's agent: no credential its harness ranks
 // above that folder's sign-in.
 const chosenOnly={CLAUDE_CODE_USE_BEDROCK:false,ANTHROPIC_API_KEY:false,CLAUDE_CODE_OAUTH_TOKEN:false,VGS_TEST_UNRELATED:true};
 function agentFailure([name,marker,choices,expected,offerCount,status,built,options],folder=name,owner=undefined){
  const world=create(path.join(scratch,folder),{choices,...options});
  if(owner!==undefined)world.owner=owner;
  for(const file of [].concat(marker??[]))write(world,...[].concat(typeof file==="string"?[file,""]:[file.file,file.value]));
  if(name==="other-agent")write(world,"agent-mutates","");
  // The review settings choose a second Claude account, one whose folder is
  // gone, or the default one while the terminal names another. Automatic
  // runs where the terminal carries a provider switch and stray credentials.
  const extra=name==="automatic-provider"?{...credentials}:{};
  if(name==="account"||name==="account-gone"||name==="saved-default"){
   const account=path.join(world.env.HOME,{account:".claude-work","account-gone":".claude-gone","saved-default":".claude"}[name]);
   if(name==="account")fs.mkdirSync(account);
   if(name!=="account-gone")Object.assign(extra,credentials);
   if(name==="saved-default")extra.CLAUDE_CONFIG_DIR=path.join(world.env.HOME,".claude-env");
   write(world,"config/vgshell/shell.json",{version:6,disabledPlugins:["vgs.updates"],packages:{review:{agent:"claude",command:"",account}}});
  }
  const result=tty(world,["run","install","--manager","aur","widget"],extra);
  assert.equal(result.status,status,name+": "+result.stdout+result.stderr);
  assert.equal(agents(world).length,expected,name);
  assert.equal(offers(world).length,offerCount,name+": review questions");
  const lines=judge.transcriptLines(result.stdout),delivered=lines.join(" ").replace(/\s+/g," ");
  // Array.from: keyed's array belongs to the judge's own context.
  const reviewed=Array.from(keyed(result,"package-review"),line=>line.slice("vgshell: package-review: ".length));
  if(name==="missing-agent")assert.deepEqual(offers(world)[1].offered,["Install without review","Skip AUR packages"],name+": no other agent to offer");
  if(name==="other-agent"){
   assert.ok(!result.stdout.includes(agentLine),name+": the agent's raw output stays off the terminal");
   const said=lines.indexOf("   "+shownLine),heading=lines.indexOf("   Messages from Claude Code");
   assert.ok(heading>=0&&said===heading+1,name+": the agent's masked line stands in its own block");
   assert.equal(lines.filter(line=>line.includes("agent limit")).length,1,name+": the agent's line is shown once");
   const shown=lines.slice(said+1).join(" ").replace(/\s+/g," ");
   assert.ok(shown.includes(unrun("Claude Code","~/.claude")),name+": one sentence names the agent, its account and the next step");
   assert.deepEqual(offers(world)[1].offered,["Use Codex","Sign in to Claude Code","Install without review","Skip AUR packages"],name+": an agent that could not run offers its sign-in");
   assert.ok(shown.includes("Messages from Codex")&&shown.includes("fixture codex warning"),name+": a warning beside a verdict is still shown");
   assert.ok(!delivered.includes("line from a recipe"),name+": recipe text Codex printed is not its message");
   assert.deepEqual(agents(world).map(call=>call.accounts),[accountsWith(world),accountsWith(world)],name+": each agent's default account starts with its variable unset");
  }
  if(name==="all-failed"){
   assert.deepEqual(offers(world)[2].offered,["Sign in to Codex","Install without review","Skip AUR packages"],name+": an agent that failed is not offered again");
   assert.equal(offers(world)[2].selected,"Skip AUR packages",name+": a sign-in that can end one VGS could not read is not the selected row");
   assert.ok(delivered.includes(unrun("Codex","~/.codex")),name+": the second agent's sentence names its account");
   assert.deepEqual(reviewed,["No review agent could run."+skipped],name+": one sentence says no review agent could run");
  }
  if(name==="skip-aur")assert.deepEqual(reviewed,[unrun("Claude Code","~/.claude")+skipped],name+": the skip keeps the agent's sentence");
  if(name==="no-verdict"){
   assert.deepEqual(offers(world)[1].offered,["Use Codex","Install without review","Skip AUR packages"],name+": an agent that ran offers no sign-in");
   assert.deepEqual(reviewed,[unanswered("Claude Code","~/.claude")+skipped],name+": the sentence names the agent, its account and the next step");
   assert.ok(keyed(result,"review-diagnostic").some(line=>line==='vgshell: review-diagnostic: agent=claude verdict="is missing"'),name+": the verdict's problem is on the log line");
  }
  if(name==="agent-killed"){
   assert.deepEqual(offers(world)[1].offered,["Use Codex","Sign in to Claude Code","Install without review","Skip AUR packages"],name+": an agent the kernel ended is a review that failed");
   assert.ok(keyed(result,"review-diagnostic").includes("vgshell: review-diagnostic: agent=claude status=SIGKILL"),name+": the signal is on the log line");
  }
  if(name==="account"){
   assert.deepEqual(agents(world)[0].accounts,accountsWith(world,"CLAUDE_CONFIG_DIR",".claude-work"),name+": the agent starts on the chosen account alone");
   assert.deepEqual(agents(world)[0].inherited,chosenOnly,name+": no inherited credential outranks the chosen account");
   assert.ok(delivered.includes("Reviewing AUR build files as your user, on the account in ~/.claude-work"),name+": the command block names the account");
  }
  if(name==="saved-default"){
   assert.deepEqual(agents(world)[0].accounts,accountsWith(world),name+": the default account starts with its variable unset");
   assert.deepEqual(agents(world)[0].inherited,chosenOnly,name+": no inherited credential outranks the default account");
  }
  if(name==="automatic-provider")assert.deepEqual(agents(world)[0].inherited,{CLAUDE_CODE_USE_BEDROCK:true,ANTHROPIC_API_KEY:false,CLAUDE_CODE_OAUTH_TOKEN:false,VGS_TEST_UNRELATED:true},
   name+": automatic keeps the harness's own provider switch and drops stray credentials");
  if(name==="account-gone"){
   assert.deepEqual(offers(world)[1].offered,["Use Codex","Install without review","Skip AUR packages"],name+": the other agent is offered, and no sign-in to a folder that is gone");
   assert.deepEqual(reviewed,[unrun("Claude Code","~/.claude-gone")+skipped],name+": the sentence names the chosen account");
   assert.ok(keyed(result,"review-diagnostic").includes("vgshell: review-diagnostic: agent=claude account=missing"),name+": the missing account is on the log line");
  }
  // A drop that could not run lets the review go on only when polkit
  // answers that nothing is held; any other failed drop ends it, with the
  // command's own cause on the diagnostic line.
  if(name.startsWith("drop-no-session"))assert.ok(world.calls().some(call=>call.name==="pkcheck"&&call.args[0]==="--action-id"),name+": polkit is asked about this process");
  if(name==="drop-failed")assert.ok(keyed(result,"review-diagnostic").some(line=>line.includes("Error revoking temporary authorizations")),name+": the drop's own cause");
  if(name==="owner-terminated")assert.deepEqual(world.calls().filter(call=>call.kind.startsWith("agent-")&&call.kind!=="agent-edit").map(call=>call.kind),["agent-term"],name+": the TERM sent to the owner reaches the agent");
  if(status===0&&built===0)assert.equal(keyed(result,"package-review").length,1,name+": the skip is the step's one review result");
  if(name==="other-agent"){
   assert.deepEqual(agents(world).map(call=>call.name),["claude","codex"],name);
   assert.equal(world.calls().filter(call=>call.kind==="agent-edit").length,1,name+": first agent changed its own recipe copy");
   const first=fs.readFileSync(path.join(world.root,"agent-evidence/0/build/widget/PKGBUILD"),"utf8");
   const second=fs.readFileSync(path.join(world.root,"agent-evidence/1/build/widget/PKGBUILD"),"utf8");
   assert.equal(second,first,name+": fallback agent reads the original tracked bytes");
   assert.ok(!second.includes("AGENT_MUTATION"),name+": first agent edits do not cross attempts");
  }
  assert.equal(builds(world).length,built,name);
  const sentence=result.stdout.slice(result.stdout.lastIndexOf("vgshell: package-review:"));
  assert.ok(!sentence.includes("user:secret")&&!sentence.includes("ghp_"),name+": sanitized reported last line");
 }
 for(const row of [
  otherAgent,
  allFailed,
  accountRow,
  defaultRow,
  automaticRow,
  ["account-gone",null,["Review","Skip AUR packages"],0,2,0,0,{}],
  ["skip-aur","agent-failed-once",["Review","Skip AUR packages"],1,2,0,0,{}],
  noVerdict,
  ["unsafe-verdict","agent-unsafe",["Review","Skip AUR packages"],1,2,0,0,{}],
  // Only a run that ended well with a verdict passes.
  ["empty-verdict",{file:"agent-reply.json",value:{text:"",status:0}},["Review","Skip AUR packages"],1,2,0,0,{}],
  ["verdict-then-failure",{file:"agent-reply.json",value:{text:"verdict clean\n",status:4}},["Review","Skip AUR packages"],1,2,0,0,{}],
  ["agent-killed","agent-killed",["Review","Skip AUR packages"],1,2,0,0,{}],
  ["missing-agent",null,["Review","Skip AUR packages"],0,2,0,0,{agents:false}],
  ["agent-interrupted","agent-interrupted",["Review"],1,1,130,0,{}],
  ["owner-terminated","agent-terminates-owner",["Review"],1,1,143,0,{}],
  ["drop-no-session","pkcheck-no-session",["Review"],1,1,0,1,{}],
  ["drop-no-session-authorized",["pkcheck-no-session","pkcheck-authorized"],["Review"],0,1,1,0,{}],
  ["drop-failed","pkcheck-failed",["Review"],0,1,1,0,{}]
 ])agentFailure(row);
 // After a failure the menu offers the same agent's other signed-in
 // accounts, never a signed-out or tried one. A choice starts that account
 // alone, and only the owner's Yes saves it, over unchanged settings. An
 // agent the owner chose does not move to another agent.
 const work="Use Claude Code account ~/.claude-work",claudeIn="Sign in to Claude Code",codexIn="Sign in to Codex",rest=["Install without review","Skip AUR packages"];
 function accountPick([name,choices,{failing=["claude/default"],edits=false,command=""},offered,started,savedFolder,built]){
  const world=create(path.join(scratch,name),{choices,settings:{agent:"claude",command}}),home=world.env.HOME,file=path.join(world.root,"config/vgshell/shell.json");
  for(const account of [".claude",".claude-work",".claude-old"])fs.mkdirSync(path.join(home,account));
  write(world,"agent-fails-accounts",failing);
  if(edits)write(world,"agent-edits-settings","");
  const before=fs.readFileSync(file,"utf8");
  const result=tty(world,["run","install","--manager","aur","widget"],{REVIEW_STATUS:JSON.stringify({"claude/default":true,"claude/.claude-work":true,"claude/.claude-old":false,"codex/default":false})});
  assert.equal(result.status,0,name+": "+result.stdout+result.stderr);
  assert.deepEqual(offers(world).slice(1).map(call=>call.offered),offered,name+": the accounts and agents offered");
  assert.deepEqual(agents(world).map(call=>{const used=call.accounts[call.name==="claude"?"CLAUDE_CONFIG_DIR":"CODEX_HOME"];return call.name+"/"+(used?path.basename(used):"default");}),started,name+": the accounts started");
  const after=fs.readFileSync(file,"utf8");
  if(savedFolder)assert.deepEqual(JSON.parse(after).packages.review,{agent:"claude",command:"",account:path.join(home,savedFolder)},name+": the chosen account is saved");
  else assert.equal(after.trimEnd(),before.trimEnd(),name+": the settings are left as they were");
  assert.equal(builds(world).length,built,name);
 }
 for(const row of [
  ["pick-saved",["Review",work,"Yes"],{},[[work,"Use Codex",claudeIn,...rest],["No","Yes"]],["claude/default","claude/.claude-work"],".claude-work",1],
  ["pick-fails",["Review",work,"Use Codex","Skip AUR packages"],{failing:["claude/default","claude/.claude-work"]},
   [[work,"Use Codex",claudeIn,...rest],["Use Codex",claudeIn,...rest],[codexIn,...rest]],["claude/default","claude/.claude-work"],null,0],
  ["pick-settings-changed",["Review",work,"Yes"],{edits:true},[[work,"Use Codex",claudeIn,...rest],["No","Yes"]],["claude/default","claude/.claude-work"],null,1],
  // The chosen Codex is signed out while a Claude account is left.
  ["pick-signed-out",["Review","Use Codex","Skip AUR packages"],{},[[work,"Use Codex",claudeIn,...rest],[codexIn,work,...rest]],["claude/default"],null,0],
  // The stand-in refuses a saved command without the review's limits. VGS
  // does not know that command's sign-in, so it offers none.
  ["pick-after-command",["Review",work],{command:"claude --verbose"},[[work,"Use Codex",...rest]],["claude/default","claude/.claude-work"],null,1]
 ])accountPick(row);
 // The sign-in runs in the terminal's foreground on the account the review
 // tried, with no live authorization, and comes back to the menu however it
 // ends. Only one that ended well, on an account its harness then reports
 // signed in, has that account offered again. A sign-in is never a review,
 // and the settings' own account is not asked about again. A sign-in that
 // can end one the account has now is announced and is selected only over no
 // row but Skip. The code each sign-in shows reaches the terminal alone.
 const again="Use Codex account ~/.codex",{SIGN_IN_CODE}=require("./status-command.js");
 // Every file a step left in WORLD that holds the code.
 function codeFiles(world){
  return [world.root,world.protectedRoot].flatMap(dir=>fs.readdirSync(dir,{recursive:true,withFileTypes:true}))
   .filter(entry=>entry.isFile()).map(entry=>path.join(entry.parentPath,entry.name)).filter(file=>fs.readFileSync(file).includes(SIGN_IN_CODE));
 }
 const signedOutLine="Codex is not signed in on the account in ~/.codex.";
 function signIns([name,choices,agent,status,failing,outcomes,offered,accounts,started,built,{sentence=signedOutLine,selected=null,announced=null,noFolder=false}={}]){
  const world=create(path.join(scratch,name),{choices,settings:{agent,command:""}}),home=world.env.HOME,file=path.join(world.root,"config/vgshell/shell.json");
  for(const account of [".claude",".claude-work"])fs.mkdirSync(path.join(home,account));
  if(noFolder)fs.rmdirSync(path.join(home,".codex"));
  write(world,"agent-fails-accounts",failing);write(world,"sign-ins.json",outcomes);
  const before=fs.readFileSync(file,"utf8"),result=tty(world,["run","install","--manager","aur","widget"],{REVIEW_STATUS:JSON.stringify(status)});
  assert.equal(result.status,0,name+": "+result.stdout+result.stderr);
  const calls=world.calls(),signs=calls.filter(call=>call.kind==="sign-in");
  assert.deepEqual(offers(world).slice(1).map(call=>call.offered),offered,name+": the menu after each step");
  assert.deepEqual(signs.map(call=>call.account),accounts,name+": the accounts signed in to");
  assert.ok(signs.every(call=>call.foreground),name+": the sign-in has the terminal");
  if(selected)assert.deepEqual(offers(world).slice(1).map(call=>call.selected),selected,name+": the selected rows");
  if(announced!==null)assert.equal((judge.transcriptLines(result.stdout).join(" ").replace(/\s+/g," ").match(/replaces the present sign-in/g)||[]).length,announced,name+": the menus that say a sign-in replaces one");
  assert.equal(result.stdout.includes(SIGN_IN_CODE),signs.length>0,name+": the terminal shows the code");
  assert.deepEqual(codeFiles(world),[],name+": no file keeps the code");
  for(const sign of signs){
   const at=calls.indexOf(sign),asked=calls.slice(0,at).map(call=>call.kind).lastIndexOf("offer");
   for(const command of ["sudo","pkcheck"])assert.ok(calls.slice(asked,at).some(call=>call.kind==="credential"&&call.name===command),name+": "+command+" drops before the sign-in");
  }
  assert.deepEqual(agents(world).map(call=>{const used=call.accounts[call.name==="claude"?"CLAUDE_CONFIG_DIR":"CODEX_HOME"];return call.name+"/"+(used?path.basename(used):"default");}),started,name+": the accounts reviewed on");
  assert.equal(fs.readFileSync(file,"utf8").trimEnd(),before.trimEnd(),name+": the settings are left as they were");
  assert.equal(builds(world).length,built,name);
  if(built===0)assert.deepEqual(Array.from(keyed(result,"package-review"),line=>line.slice("vgshell: package-review: ".length)),[sentence+skipped],name+": no sign-in reads as a review");
 }
 const signedOut={"claude/default":false,"claude/.claude-work":false,"codex/default":false};
 for(const row of [
  ["sign-in-works",["Review",codexIn,again],"codex",signedOut,[],["works"],[[codexIn,...rest],[again,...rest]],["codex/default"],["codex/default"],1],
  ["sign-in-left",["Review",codexIn,codexIn,codexIn,"Skip AUR packages"],"codex",signedOut,[],["interrupt","fails","unconfirmed"],
   [[codexIn,...rest],[codexIn,...rest],[codexIn,...rest],[codexIn,...rest]],["codex/default","codex/default","codex/default"],[],0],
  // Codex ends the account's sign-in before it asks for the next one.
  ["sign-in-replaces",["Review","Use Codex",codexIn,"Skip AUR packages"],"claude",{"claude/default":true,"codex/default":true},["claude/default","codex/default"],["interrupt"],
   [["Use Codex",claudeIn,...rest],[codexIn,...rest],[codexIn,...rest]],["codex/default"],["claude/default","codex/default"],0,
   {sentence:"No review agent could run.",selected:["Use Codex","Skip AUR packages",codexIn],announced:2}],
  ["sign-in-unread",["Review",codexIn,"Skip AUR packages"],"codex",signedOut,[],["unreadable"],[[codexIn,...rest],[codexIn,...rest]],["codex/default"],[],0,
   {sentence:"VGS could not confirm the sign-in to Codex on the account in ~/.codex: a sign-in check failed.",selected:[codexIn,"Skip AUR packages"],announced:1}],
  // Codex makes its default folder as it signs in, so a user who never did
  // has none.
  ["sign-in-first",["Review","Skip AUR packages"],"codex",signedOut,[],[],[["Use Claude Code",codexIn,...rest]],[],[],0,
   {sentence:unrun("Codex","~/.codex"),announced:0,noFolder:true}],
  ["sign-in-chosen",["Review",work,claudeIn,claudeIn,"Use Codex",work,"No"],"claude",{"claude/default":true,"claude/.claude-work":true},["claude/default","claude/.claude-work","codex/default"],["fails","works"],
   [[work,"Use Codex",claudeIn,...rest],["Use Codex",claudeIn,...rest],["Use Codex",claudeIn,...rest],[work,"Use Codex",...rest],[work,codexIn,...rest],["No","Yes"]],
   ["claude/.claude-work","claude/.claude-work"],["claude/default","claude/.claude-work","codex/default","claude/.claude-work"],1]
 ])signIns(row);
 // The same sign-in where the step is recorded: under the log an update
 // keeps (pipeline.sh runs vgs_tui_log --build-progress), and in a run whose
 // build then fails, whose record carries the failed step's last lines.
 {
  const settings={agent:"codex",command:""},choices=["Review",codexIn,again],status={REVIEW_STATUS:JSON.stringify(signedOut)};
  const run=(world,command)=>cp.spawnSync("/usr/bin/script",["-qec",command.map(q).join(" "),"/dev/null"],{env:{...world.env,...status,SHELL:"/usr/bin/bash"},encoding:"utf8",timeout:60000});
  const lib=path.resolve(__dirname,"../../../bin/lib/tui.sh");
  let world=create(path.join(scratch,"sign-in-logged"),{choices,settings});
  const log=path.join(world.root,"update.log"),script=path.join(world.root,"update.sh");
  fs.writeFileSync(script,"source "+q(lib)+"\nvgs_tui_log --build-progress "+q(log)+" "+q(log)+' "$@"\n"$@"\n');write(world,"sign-ins.json",["works"]);
  let result=run(world,["/usr/bin/bash",script,process.execPath,world.owner,"run","install","--manager","aur","widget"]);
  assert.equal(result.status,0,"sign-in-logged: "+result.stdout+result.stderr);
  assert.equal(builds(world).length,1,"sign-in-logged: the review after the sign-in goes on");
  assert.ok(result.stdout.includes(SIGN_IN_CODE),"sign-in-logged: the terminal shows the code");
  assert.ok(fs.readFileSync(log,"utf8").includes("Codex is signed in"),"sign-in-logged: the log keeps the step around it");
  assert.deepEqual(codeFiles(world),[],"sign-in-logged: no file keeps the code");
  world=create(path.join(scratch,"sign-in-failed-step"),{choices,settings});
  const records=path.join(world.env.XDG_RUNTIME_DIR,"vgshell/tui");
  write(world,"sign-ins.json",["works"]);write(world,"build.json",{first:{status:1}});
  result=run(world,["/usr/bin/bash",path.resolve(__dirname,"../../../bin/vgshell-tui"),"present","--presentation","plain","--record","core/requirements-install","--run","signin1","--record-dir",records,"--app-id","vgs-test","--window-title","Test","--",
   process.execPath,world.owner,"run","install","--manager","aur","widget"]);
  assert.equal(result.status,1,"sign-in-failed-step: "+result.stdout+result.stderr);
  assert.ok(result.stdout.includes(SIGN_IN_CODE),"sign-in-failed-step: the terminal shows the code");
  const record=JSON.parse(fs.readFileSync(path.join(records,"core@requirements-install@signin1.ended.json"),"utf8"));
  assert.ok(record.package.lines?.length,"sign-in-failed-step: the record carries the step's last lines: "+JSON.stringify(record.package));
  assert.deepEqual(codeFiles(world),[],"sign-in-failed-step: no file keeps the code");
 }
 // Paru's leading flags and untrusted tracked metadata cannot widen the
 // file-manager path or installed-script lookup before review.
 for(const [name,scenario] of [
  ["foreign-leading",{foreignLeading:true}],
  ["metadata-path",{packages:[{base:"widget",names:["../outside"]}]}]
 ]){
  const world=create(path.join(scratch,name),{choices:[]});
  write(world,"hook-world.json",scenario);
  const result=tty(world,["run","install","--manager","aur","widget"]);
  assert.equal(result.status,1,name+": "+result.stdout+result.stderr);
  assert.equal(agents(world).length,0,name);assert.equal(builds(world).length,0,name);
 }
 // Bootstrap reviews its existing fetched clone through the same operation.
 // A Skip of paru there skips the helper, as a Skip of every target does.
 for(const [name,flag] of [["bootstrap",null],["bootstrap-skip","paru"]]){
  const {cloneRecipe}=require("./world.js"),world=create(path.join(scratch,name),{choices:flag?["Review","@skip"]:["Review"],gitStandIn:true});
  if(flag)write(world,"dependency-world.json",{flag});
  const clone=cloneRecipe(world,"paru"),answer=path.join(world.root,"ended.json");
  const code='require(process.argv[1]).bootstrap(process.argv[2]).then(ended=>{require("node:fs").writeFileSync(process.argv[3],JSON.stringify(ended));})';
  const command=[process.execPath,"-e",code,path.resolve(__dirname,"../../../bin/lib/pkg-review.js"),clone,answer].map(q).join(" ");
  const result=cp.spawnSync("/usr/bin/script",["-qec",command,"/dev/null"],{env:{...world.env,SHELL:"/usr/bin/bash"},encoding:"utf8",timeout:60000});
  assert.equal(result.status,0,name+": "+result.stdout+result.stderr);assert.equal(agents(world).length,1,name);
  const ended=JSON.parse(fs.readFileSync(answer,"utf8"));
  assert.deepEqual(ended&&{status:ended.status,kind:ended.outcome.kind},flag?{status:0,kind:"package-skipped"}:null,name+": review outcome");
  assert.ok(!world.calls().some(call=>call.name==="git"&&call.args.includes("clone")),name+": no second fetch");
  assert.ok(fs.existsSync(path.join(clone,"PKGBUILD")),name+": original build clone remains");
 }
 // A check-only failure retries through the same hook and tree store,
 // without asking the VGS review question a second time.
 {
  const world=create(path.join(scratch,"immediate-retry"),{choices:["Install without review","Retry without tests"]}),target="vgs-fixture-check-only";
  write(world,"build.json",{first:{transcript:"paru-check-only",status:1},retry:{status:0}});
  const result=tty(world,["run","install","--manager","aur",target]);
  assert.equal(result.status,0,result.stdout+result.stderr);
  assert.equal(builds(world).length,2,"immediate retry: one additional build");
  assert.equal(offers(world).length,2,"immediate retry: only initial review and retry choices");
  assert.equal(builds(world).filter(call=>call.args.includes("--nocheck")).length,1,"immediate retry: tests skipped once");
  assert.equal(world.calls().filter(call=>call.kind==="devel-completion").length,1,"immediate retry: tracking follows successful install once");
 }
 // An upgrade's check-only failure of one pending package, while paru built
 // the other, offers its retry in the same run. The retry's view holds the
 // same tree, so its stored verdict asks no second review. OWNER, when
 // given, is a control's copy of bin/vgshell-pkg.
 function upgradeRetry(folder="upgrade-retry",owner=undefined){
  const world=create(path.join(scratch,folder),{choices:["Review","Retry without tests"]}),target="vgs-fixture-check-only";
  if(owner!==undefined)world.owner=owner;
  write(world,"dependency-world.json",{pending:[target,"vgs-fixture-check-pass"]});
  write(world,"build.json",{first:{transcript:"paru-2.2-batch-install",status:1},retry:{status:0}});
  const result=tty(world,["run","upgrade","--manager","aur"]);
  assert.equal(result.status,0,"upgrade retry: "+result.stdout+result.stderr);
  assert.equal(agents(world).length,1,"upgrade retry: one agent review");
  const retried=builds(world).filter(call=>call.args.includes("--nocheck"));
  assert.deepEqual(retried.map(call=>call.args.slice(call.args.indexOf("--")+1)),[[target]],"upgrade retry: one test-skipping build of the failed package");
  assert.ok(keyed(result,"package-result").some(line=>line.includes(target)),"upgrade retry: a result line names the package the retry installed");
 }
 upgradeRetry();
 // The test-skipping retry runs paru's review and build guard again. Its
 // fresh fetch, flagged and skipped there, is refused, and the check
 // failure keeps its outcome beside the skip's result line.
 {
  const target="vgs-fixture-check-only",world=create(path.join(scratch,"retry-skipped"),{choices:["Review","Retry without tests","Review","@skip"]});
  write(world,"dependency-world.json",{pending:[target,"vgs-fixture-check-pass"],flagOnRepeat:true});
  write(world,"build.json",{first:{transcript:"paru-2.2-batch-install",status:1},retry:{status:0}});
  write(world,"change-tree-on-repeat","");
  const result=tty(world,["run","upgrade","--manager","aur"]);
  assert.equal(result.status,1,"retry-skipped: "+result.stdout+result.stderr);
  const calls=world.calls().filter(call=>call.kind==="helper-start");
  assert.equal(calls.length,2,"retry-skipped: the build and its retry");
  assert.ok(calls.every(call=>call.args.includes("--makepkg")),"retry-skipped: each call builds through the guard");
  assert.equal(agents(world).length,2,"retry-skipped: the retry's fresh tree is reviewed");
  assert.deepEqual(offers(world).map(call=>call.choice),["Review","Retry without tests","Review","Skip "+target],"retry-skipped: questions");
  assert.deepEqual(refusedBases(result),[target],"retry-skipped: the guard refuses the skipped retry");
  assert.equal(world.calls().filter(call=>call.kind==="makepkg"&&call.args.includes("--nocheck")).length,0,"retry-skipped: no test-skipping makepkg runs");
  assert.equal(keyed(result,"package-result").filter(line=>line.includes(target)).length,1,"retry-skipped: one skip result line");
 }
 // A requirement failure holds one retry. Claiming consumes it once, and
 // the retry enters current file-manager review before disabling tests.
 {
  const world=create(path.join(scratch,"held-retry"),{choices:["Install without review","Stop"]});
  const records=path.join(world.env.XDG_RUNTIME_DIR,"vgshell/tui"),key="core/requirements-install",target="vgs-fixture-check-only";
  function present(run,args){
   const command=["/usr/bin/bash",path.resolve(__dirname,"../../../bin/vgshell-tui"),"present","--presentation","plain","--record",key,"--run",run,"--record-dir",records,"--app-id","vgs-test","--window-title","Test","--",process.execPath,world.owner,...args].map(q).join(" ");
   const result=cp.spawnSync("/usr/bin/script",["-qec",command,"/dev/null"],{env:{...world.env,SHELL:"/usr/bin/bash"},encoding:"utf8",timeout:60000});
   const file=path.join(records,"core@requirements-install@"+run+".ended.json");
   return {...result,record:fs.existsSync(file)?JSON.parse(fs.readFileSync(file,"utf8")):null};
  }
  write(world,"build.json",{first:{transcript:"paru-check-only",status:1},retry:{status:0}});
  let result=present("held1",["run","install","--manager","aur",target]);
  assert.equal(result.status,1,result.stdout+result.stderr);
  assert.deepEqual(result.record.package.retry,{originRun:"held1",state:"available"});
  write(world,"choices.json",["Review"]);
  result=present("held2",["retry","held1"]);
  assert.equal(result.status,0,result.stdout+result.stderr);
  assert.equal(result.record.package.testsSkipped,true);
  assert.equal(agents(world).length,1,"held retry: current recipe reviewed");
  result=present("held3",["retry","held1"]);
  assert.equal(result.status,1,"held retry: only one claim");
  assert.equal(builds(world).filter(call=>call.args.includes("--nocheck")).length,1,"held retry: exactly one test-skipping build");
  write(world,"choices.json",["esc"]);
  result=present("held4",["run","install","--manager","aur",target]);
  assert.equal(result.status,130,result.stdout+result.stderr);
  assert.deepEqual(result.record.package,{kind:"package-cancelled",manager:"aur",status:130},"review cancellation keeps the presenter's typed outcome");

 }
 // Every settings persistence mode keeps its existing Config contract.
 for(const mode of ["offline","offline-previous","offline-copy-blocked","offline-editor-blocked","offline-editor-changed","saved-off","offline-race","live-confirm","live-unconfirmed","concurrent","malformed","future","unreadable"]){
  const world=create(path.join(scratch,"settings-"+mode),{settings:{agent:"",command:""}});
  const result=cp.spawnSync(process.execPath,[path.join(__dirname,"settings.js"),world.root,mode],{env:world.env,encoding:"utf8",timeout:30000});
  assert.equal(result.status,0,result.stdout+result.stderr);
 }
 // The editors' owner verbs. The account offers are each folder discovery
 // lists for the choices' agent, its default first, as the editor shows
 // it. The saved account reads as the review would use it: a folder that
 // is gone is not found, and one discovery lists for another agent leaves
 // this agent automatic. A change goes through PackageReview.reviewChange,
 // so another agent drops the saved account. OWNER, when given, is a
 // control's copy of bin/vgshell-pkg.
 function editorVerbs(folder="settings-editor",owner=undefined){
  const world=create(path.join(scratch,folder));
  if(owner!==undefined)world.owner=owner;
  const verb=(...args)=>{
   const read=cp.spawnSync(process.execPath,[world.owner,...args],{env:world.env,encoding:"utf8",timeout:30000});
   assert.equal(read.status,0,"review settings "+args[0]+": "+read.stderr);
   return read.stdout;
  };
  const home=world.env.HOME,work=path.join(home,".claude-work");
  for(const name of [".claude-work",".2codex"])fs.mkdirSync(path.join(home,name));
  for(const [agent,want] of [["claude",[".claude",".claude-work"]],["codex",[".codex",".2codex"]]])
   assert.deepEqual(verb("review-settings-accounts",JSON.stringify({agent,command:""})).split("\n").filter(Boolean).map(line=>line.split("\t")),
    want.map(name=>[path.join(home,name),"~/"+name]),"review settings accounts: "+agent);
  for(const [name,settings,want] of [
   ["automatic",{agent:"claude",command:""},"automatic"],
   ["chosen",{agent:"claude",command:"",account:work},"chosen\t~/.claude-work"],
   ["gone",{agent:"claude",command:"",account:path.join(home,".claude-gone")},"missing\t~/.claude-gone"],
   ["another agent's folder",{agent:"codex",command:"",account:work},"automatic"]
  ])assert.equal(verb("review-settings-account",JSON.stringify(settings)).trim(),want,"review settings account: "+name);
  const change=(settings,key,value)=>JSON.parse(verb("review-settings-change",JSON.stringify(settings),key,JSON.stringify(value)));
  assert.deepEqual(change({agent:"claude",command:"",account:work},"agent","codex"),{agent:"codex",command:""},"review settings change: another agent drops the account");
  assert.deepEqual(change({agent:"claude",command:"",account:work},"agent","claude"),{agent:"claude",command:"",account:work},"review settings change: the same agent keeps the account");
 }
 editorVerbs();
 // Controls: a copy of the owner with one rule of pkg-review.js, or of
 // FILE, removed fails the case that holds the rule, at that rule's own
 // assertion. The copy's bin/ is its own, so the launcher paru runs is the
 // copy's; the rest of the checkout is linked.
 const repo=path.resolve(__dirname,"../../..");
 for(const [name,needle,replacement,rerun,fails,file="bin/lib/pkg-review.js"] of [
  ["updates-repair","if (repaired !== old) fs.chmodSync(dir, repaired);","void repaired;",owner=>updatesRoot("control-updates-repair",owner),/^updates review: admitted after check:/],
  ["runtime-repair",'return repairedFolder(path.join(real, "vgshell"), 0o022);','return ownedFolder(path.join(real, "vgshell"), 0o022);',owner=>updatesRoot("control-runtime-repair",owner),/^updates review: admitted after check:/],
  ["updates-folder-repair",'repairedFolder(path.join(runtimeRoot(), "updates"), 0o077)','ownedFolder(path.join(runtimeRoot(), "updates"))',owner=>updatesRoot("control-updates-folder-repair",owner),/^updates review: admitted over an older updates folder:/],
  ["chmod-before-check","    ownedDirectory(dir, 0);\n    const old","    const old",owner=>unsafeUpdatesRoot("link","control-chmod-before-check",owner),/^link: the linked folder keeps its mode$/],
  ["chmod-before-check-parent","    ownedDirectory(dir, 0);\n    const old","    const old",owner=>unsafeUpdatesRoot("parent-link","control-chmod-before-check-parent",owner),/^parent-link: the linked folder keeps its mode$/],
  ["updates-link",
   "const stat = fs.lstatSync(dir);\n    if (!stat.isDirectory() || stat.uid !== process.getuid() || (stat.mode & forbiddenMode) || fs.realpathSync(dir) !== dir)",
   "const stat = fs.statSync(dir);\n    if (!stat.isDirectory() || stat.uid !== process.getuid() || (stat.mode & forbiddenMode))",
   owner=>unsafeUpdatesRoot("link","control-updates-link",owner),/^link: (?:unsafe updates root refused|the linked folder keeps its mode)$/],
  ["updates-foreign","!stat.isDirectory() || stat.uid !== process.getuid() || (stat.mode & forbiddenMode)","!stat.isDirectory() || (stat.mode & forbiddenMode)",owner=>unsafeUpdatesRoot("foreign","control-updates-foreign",owner),/^foreign: unsafe updates root refused$/],
  ["tracking-old-shape","!Array.isArray(state[base])","!Array.isArray(state[base]?.repos)",owner=>devel(develCurrent,"control-tracking-old-shape",owner),/^devel-paru-2.2.0: untracked devel base result$/,"bin/vgshell-pkg"],
  // helperReviewCovered's named-target branch, which reinstall takes.
  ["reinstall-reviewed","let targets = names;","let targets = [];",owner=>bypass(publisherReinstall,"control-reinstall-reviewed",owner),/^publisher-reinstall: (?:agent count|review questions|helper review choice)$/],
  ["unnamed-account",'" on the account in " + shownFolder(account.directory)','""',owner=>agentFailure(otherAgent,"control-unnamed-account",owner),/^other-agent: one sentence names the agent, its account and the next step$/],
  ["account-variable","else out[row.variable] = account.directory;","else delete out[row.variable];",owner=>agentFailure(accountRow,"control-account-variable",owner),/^account: the agent starts on the chosen account alone$/],
  ["outranking-kept","for (const name of (account.chosen ? row.outranks : row.strays) || []) delete out[name];","void row;",owner=>agentFailure(accountRow,"control-outranking-kept",owner),/^account: no inherited credential outranks the chosen account$/],
  ["automatic-strips-provider","(account.chosen ? row.outranks : row.strays)","row.outranks",owner=>agentFailure(automaticRow,"control-automatic-strips-provider",owner),/^automatic-provider: automatic keeps the harness's own provider switch and drops stray credentials$/],
  ["automatic-keeps-strays","(account.chosen ? row.outranks : row.strays)","(account.chosen ? row.outranks : [])",owner=>agentFailure(automaticRow,"control-automatic-keeps-strays",owner),/^automatic-provider: automatic keeps the harness's own provider switch and drops stray credentials$/],
  ["default-variable-set",'if (account.source === "default") delete out[row.variable];\n    else out[row.variable] = account.directory;',"out[row.variable] = account.directory;",owner=>agentFailure(defaultRow,"control-default-variable-set",owner),/^saved-default: the default account starts with its variable unset$/],
  ["no-verdict-next-step",'" but gave no verdict VGS can use. Choose another account or agent in the review settings."','" but gave no verdict VGS can use."',owner=>agentFailure(noVerdict,"control-no-verdict-next-step",owner),/^no-verdict: the sentence names the agent, its account and the next step$/],
  ["skip-one-line",'"\\nYou chose to skip the AUR packages."','" You chose to skip the AUR packages."',owner=>agentFailure(noVerdict,"control-skip-one-line",owner),/^no-verdict: the sentence names the agent, its account and the next step$/],
  ["editor-own-change","judge.reviewChange(JSON.parse(args[0]), args[1], JSON.parse(args[2]))","{ ...JSON.parse(args[0]), [args[1]]: JSON.parse(args[2]) }",owner=>editorVerbs("control-editor-own-change",owner),/^review settings change: another agent drops the account$/,"bin/vgshell-pkg"],
  ["editor-other-agent-not-found",'account.state === "account" && account.directory === saved ?','account.state === "account" ?',owner=>editorVerbs("control-editor-other-agent-not-found",owner),/^review settings account: another agent's folder$/],
  ["failed-offered-again","entry => entry.agent === row.id);","(entry, at) => at === tried.length - 1 && entry.agent === row.id);",owner=>agentFailure(allFailed,"control-failed-offered-again",owner),/^all-failed: an agent that failed is not offered again$/],
  ["no-agent-sentence",'const none = offers.length === 0 && plan.state !== "none" ? NO_AGENT : "";','const none = "";',owner=>agentFailure(allFailed,"control-no-agent-sentence",owner),/^all-failed: one sentence says no review agent could run$/],
  ["upgrade-unclassified",'["install", "reinstall", "update", "upgrade", "engine-rebuild"].includes(r.plan.action)','["install", "reinstall", "update", "engine-rebuild"].includes(r.plan.action)',owner=>upgradeRetry("control-upgrade-unclassified",owner),/^upgrade retry: /,"bin/vgshell-pkg"],
  ["tracking-error-unread",'if (status !== 0 || review.judge.transcriptLines(stderr).some(line => line.startsWith("error:")))','if (status !== 0)',owner=>devel(develError,"control-tracking-error-unread",owner),/^devel-error: the tracking error is one result line$/,"bin/vgshell-pkg"]
 ]){
  const tree=path.join(scratch,"owner-"+name);
  fs.mkdirSync(tree);fs.cpSync(path.join(repo,"bin"),path.join(tree,"bin"),{recursive:true});
  for(const entry of ["VERSION","shell","config","packaging"])fs.symlinkSync(path.join(repo,entry),path.join(tree,entry));
  const copied=path.join(tree,file),source=fs.readFileSync(copied,"utf8");
  assert.equal(source.split(needle).length-1,1,name+": one rule to remove");
  fs.writeFileSync(copied,source.replace(needle,replacement));
  let caught=null;
  try{rerun(path.join(tree,"bin/vgshell-pkg"));}catch(error){caught=error;}
  // Node appends a diff after an assert.equal message; judge its own line.
  assert.ok(caught?.code==="ERR_ASSERTION"&&fails.test(caught.message.split("\n")[0]),"the "+name+" mutant passes: "+(caught?.message??"no failure"));
 }
 console.log("test-package-review-runtime: ok");
}finally{fs.rmSync(scratch,{recursive:true,force:true});}
