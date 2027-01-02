#!/usr/bin/env node
// The package review judge's behavior at its shared production boundary.
"use strict";
const assert=require("node:assert/strict"),fs=require("node:fs"),os=require("node:os"),path=require("node:path");
const {load}=require("../../../bin/lib/qml-library.js");
const file=path.join(__dirname,"../../../shell/Core/PackageReview.js");
const same=(a,b,message)=>assert.deepEqual(JSON.parse(JSON.stringify(a)),b,message);
// The 1password install script at AUR commit e4388fb, 8.12.38, which
// d0a8a7e, 8.12.40, ships unchanged. It sets a setgid bit and adds a group.
const ONEPASSWORD_INSTALL = `# Do not add your user, or any others, to this group.
GROUP_NAME="onepassword"

app_group_exists() {
    if [ $(getent group "\${GROUP_NAME}") ]; then
        true
    else
        false
    fi
}

setup_browser_helper() {
    # Setup the Core App Integration helper binary with the correct permissions and group
    BROWSER_SUPPORT_PATH="/opt/1Password/1Password-BrowserSupport"

    chgrp "\${GROUP_NAME}" $BROWSER_SUPPORT_PATH
    chmod g+s $BROWSER_SUPPORT_PATH
}

pre_install() {
    if app_group_exists; then
        : # Do nothing
    else
        groupadd "\${GROUP_NAME}"
    fi
}

pre_upgrade() {
    if app_group_exists; then
        : # Do nothing
    else
        groupadd "\${GROUP_NAME}"
    fi
}

post_install() {
    setup_browser_helper
}

post_upgrade() {
    setup_browser_helper
}

post_remove() {
    if app_group_exists; then
        groupdel "\${GROUP_NAME}"
    fi
}
`;


function verify(logic) {
  const recipe=fs.readFileSync(path.join(__dirname,"../pkg/aur-x86.SRCINFO"),"utf8");
  for(const [label,text,name,base,want] of [
    ["base architecture",recipe,"need-two","need-two-base",["x86_64"]],
    ["CRLF recipe",recipe.replace(/\n/g,"\r\n"),"need-two","need-two-base",["x86_64"]],
    ["split override",recipe+"\tarch = aarch64\npkgname = sibling\n\tarch = any\n","need-two","need-two-base",["aarch64"]],
    ["split sibling",recipe+"pkgname = sibling\n\tarch = any\n","need-two","need-two-base",["x86_64"]],
    ["architecture independent",recipe.replace("x86_64","any"),"need-two","need-two-base",["any"]],
    ["wrong package",recipe,"other","need-two-base",null],
    ["wrong base",recipe,"need-two","other-base",null],
    ["missing architecture",recipe.replace("\tarch = x86_64\n",""),"need-two","need-two-base",null],
    ["malformed architecture",recipe.replace("x86_64","'x86_64'"),"need-two","need-two-base",null]
  ]) assert.deepEqual(JSON.parse(JSON.stringify(logic.srcinfoArchitectures(text,name,base))),want,"recipe architecture: "+label);
  // [settings, agents found, initial row, preference, availability, asks]:
  // either saved choice answers the offer, independent of availability.
  const cases = [
    [{enabled:true}, [], "review", "on", "unavailable", false],
    [{enabled:true,agent:"codex"}, ["codex"], "review", "on", "available", false],
    [{enabled:false,agent:"claude"}, ["claude"], "decline", "off", "available", false],
    [{enabled:false}, [], "decline", "off", "unavailable", false],
    [{agent:"codex"}, ["codex"], "review", "absent", "available", true],
    [{agent:"codex"}, [], "review", "absent", "unavailable", true],
    [{}, ["claude"], "review", "absent", "available", true],
    [{}, [], "decline", "absent", "unavailable", true],
    [{command:"/abs/agent --flag"}, [], "review", "absent", "unavailable", true]
  ];
  for(const [settings,found,action,preference,availability,ask] of cases) {
    const result=logic.initialChoice(settings,found),row=JSON.stringify(settings);
    assert.equal(result.action,action,row);assert.equal(result.preference,preference,row);assert.equal(result.availability,availability,row);assert.equal(result.ask,ask,row);
  }
  // [name, resolved through the AUR helper, the recipes or null, publisher]:
  // VGS publishes through the AUR alone, so a name from any pacman
  // repository, one named aur included, is third-party, and unread recipes
  // never exempt a package.
  const published=["vgshell","vgshell-git","vgshell-quickshell"];
  for(const [name,viaAur,recipes,want] of [
    ["vgshell-git",true,published,"vgs"],
    ["vgshell-quickshell",true,published,"vgs"],
    ["cpptrace",true,published,"third-party"],
    ["vgshell-git",false,published,"third-party"],
    ["vgshell-git",true,null,"unread"],
    ["widget",true,null,"unread"],
    ["vgshell-git",false,null,"third-party"]
  ])assert.equal(logic.publisher(name,viaAur,recipes),want,"publisher: "+name+(viaAur?" through the AUR":" from a repository"));
  // A split recipe's .SRCINFO, as makepkg --printsrcinfo writes it.
  same(logic.srcinfoFields("pkgbase = vgshell\n\tpkgver = 1.0\n\n# a comment\npkgname = vgshell\npkgname = vgshell-extra\n\tinstall = vgshell.install\n"),
    [{key:"pkgbase",value:"vgshell"},{key:"pkgver",value:"1.0"},{key:"pkgname",value:"vgshell"},{key:"pkgname",value:"vgshell-extra"},{key:"install",value:"vgshell.install"}]);
  same(logic.reviewChoices(["codex","claude"]).map(a=>a.value),["claude","codex"]);
  same(logic.commandWords(' cmd "word quoted" $(literal)'),["cmd",'"word','quoted"',"$(literal)"]);
  assert.equal(logic.reviewPlan({agent:"codex"},["claude"]).state,"missing");
  same(logic.reviewPlan({command:"/abs/agent --flag"},["/abs/agent"]).command,["/abs/agent","--flag"]);
  // Claude runs in print mode, -p, which asks no workspace trust question.
  const claudeWords=["claude","-p","--model","opus","--effort","medium","--tools","Read,Glob,Grep,Write","--strict-mcp-config","--permission-mode","dontAsk","--no-chrome"];
  same(logic.reviewPlan({agent:"claude"},["claude"]).command,claudeWords,"claude command line");
  const codexWords=["codex","exec","-m","gpt-6.1-sol","--effort","medium","-c","approval_policy=never","--sandbox","read-only","--ignore-rules","--disable","hooks","--disable","plugins","--disable","apps","-c","notify=[]","--skip-git-repo-check","--ephemeral","--output-last-message=verdict"];
  same(logic.reviewPlan({agent:"codex"},["codex"]).command,codexWords);
  // [settings, found, the launch of the review whose evidence folder is
  // /run/work/review-a/evidence beside the agent home /run/work/agent]:
  // Claude adds that folder and the one rule naming its verdict in the
  // absolute //path form, and starts in the home; Codex starts in that
  // evidence folder. A saved command runs as written, in the home when its
  // first word is claude and in the evidence folder for any other agent.
  // The prompt asks for the verdict as the final message exactly where the
  // command makes that message the verdict file.
  const review={home:"/run/work/agent",evidence:"/run/work/review-a/evidence"};
  for(const [settings,found,want] of [
    [{agent:"claude"},["claude"],{argv:claudeWords.concat(["--add-dir=/run/work/review-a/evidence","--allowedTools=Edit(//run/work/review-a/evidence/verdict)"]),cwd:"/run/work/agent"}],
    [{agent:"codex"},["codex"],{argv:codexWords.concat("--json"),cwd:"/run/work/review-a/evidence",reply:true}],
    [{command:codexWords.join(" ")},["codex"],{argv:codexWords,cwd:"/run/work/review-a/evidence",reply:true}],
    [{command:"codex --sandbox workspace-write"},["codex"],{argv:["codex","--sandbox","workspace-write"],cwd:"/run/work/review-a/evidence"}],
    [{command:"claude --model opus"},["claude"],{argv:["claude","--model","opus"],cwd:"/run/work/agent"}],
    [{command:"opencode run"},["opencode"],{argv:["opencode","run"],cwd:"/run/work/review-a/evidence"}]
  ]){
    const {promptEnd,...launch}=logic.reviewCommand(logic.reviewPlan(settings,found),review),{reply=false,...wanted}=want;
    same(launch,wanted);assert.equal(promptEnd!=="",reply,"verdict as the final message: "+launch.argv.join(" "));
  }
  // [name, agent, saved account, account folders as bin/lib/account-folders.js
  // lists them, the account the review runs on]. Automatic takes the folder
  // the harness's variable names, else its default, never a sibling, and
  // keeps the source discovery listed it under and whether SAVED chose it.
  const folder=(provider,directory,source)=>({provider,directory,label:"x",source});
  const listed=[folder("claude","/h/.claude","default"),folder("codex","/h/.codex","default"),folder("claude","/h/.claude-work","folder"),folder("codex","/h/.2codex","folder")];
  for(const [name,agent,saved,folders,want] of [
    ["automatic",  "claude","",listed,{state:"account",directory:"/h/.claude",source:"default",chosen:false}],
    ["automatic codex","codex","",listed,{state:"account",directory:"/h/.codex",source:"default",chosen:false}],
    ["the variable's folder first","claude","",[folder("claude","/x/claude-env","explicit"),...listed],{state:"account",directory:"/x/claude-env",source:"explicit",chosen:false}],
    ["a saved sibling","claude","/h/.claude-work",listed,{state:"account",directory:"/h/.claude-work",source:"folder",chosen:true}],
    ["a saved default under a variable","claude","/h/.claude",[folder("claude","/x/claude-env","explicit"),...listed],{state:"account",directory:"/h/.claude",source:"default",chosen:true}],
    ["a saved folder that is gone","claude","/h/.claude-gone",listed,{state:"missing",directory:"/h/.claude-gone"}],
    ["another agent's saved folder","codex","/h/.claude-work",listed,{state:"account",directory:"/h/.codex",source:"default",chosen:false}],
    ["no default, only a sibling","claude","",listed.filter(row=>row.source==="folder"),{state:"missing",directory:null}],
    ["no folders","claude","",[],{state:"missing",directory:null}],
    ["a command no row names","opencode","",listed,{state:"none"}],
    ["no agent",null,"",listed,{state:"none"}]
  ])same(logic.reviewAccount(agent,saved,folders),want,"review account: "+name);
  // [name, saved settings, the editor's key and value, the settings it
  // writes]. An account belongs to the agent it was chosen for.
  for(const [name,saved,key,value,want] of [
    ["another agent drops the account",{agent:"claude",account:"/h/.claude-work",command:""},"agent","codex",{agent:"codex",command:""}],
    ["automatic drops a named agent's account",{agent:"claude",account:"/h/.claude-work"},"agent","",{agent:""}],
    ["an agent drops automatic's account",{account:"/h/.claude-work"},"agent","claude",{agent:"claude"}],
    ["the same agent keeps the account",{agent:"claude",account:"/h/.claude-work"},"agent","claude",{agent:"claude",account:"/h/.claude-work"}],
    ["automatic again keeps the account",{account:"/h/.claude-work"},"agent","",{account:"/h/.claude-work",agent:""}],
    ["an account is chosen",{agent:"codex"},"account","/h/.2codex",{agent:"codex",account:"/h/.2codex"}],
    ["a command keeps the account",{agent:"claude",account:"/h/.claude-work"},"command","claude -p",{agent:"claude",account:"/h/.claude-work",command:"claude -p"}],
    ["automatic before installing removes the preference",{enabled:true,account:"/h/.claude-work"},"enabled",null,{account:"/h/.claude-work"}],
    ["no saved settings",{},"account","",{account:""}]
  ]){
    const before=JSON.stringify(saved);
    same(logic.reviewChange(saved,key,value),want,"review change: "+name);
    assert.equal(JSON.stringify(saved),before,"review change keeps its input: "+name);
  }
  // [name, verdict text, the packages reviewed, the judgement]
  const verdictRows = [
    ["clean", "verdict clean\n", ["a"], { ok: true, verdict: "clean", flags: [] }],
    ["flagged", "verdict flagged\nflag a A new source domain.\nflag b It runs curl into sh.\n", ["a", "b", "c"], { ok: true, verdict: "flagged", flags: [{ name: "a", concern: "A new source domain." }, { name: "b", concern: "It runs curl into sh." }] }],
    ["empty", "", ["a"], { ok: false, error: "line=1" }],
    ["another first line", "all good\n", ["a"], { ok: false, error: "line=1" }],
    ["clean with a flag", "verdict clean\nflag a x\n", ["a"], { ok: false, error: "verdict=clean flags=1" }],
    ["flagged with no flag", "verdict flagged\n", ["a"], { ok: false, error: "verdict=flagged flags=0" }],
    ["a flag for a package not reviewed", "verdict flagged\nflag z x\n", ["a"], { ok: false, error: "line=2" }],
    ["a package flagged twice", "verdict flagged\nflag a x\nflag a y\n", ["a"], { ok: false, error: "line=3" }],
    ["a flag with no concern", "verdict flagged\nflag a\n", ["a"], { ok: false, error: "line=2" }],
    ["a control character", "verdict flagged\nflag a x\ty\n", ["a"], { ok: false, error: "control-character" }]
  ];
  for (const [name, text, reviewed, want] of verdictRows) same(logic.parseVerdict(text, reviewed), want, "verdict: " + name);

  // The install script is judged by its change: the 1password pair is
  // unchanged, so its setgid bit and group are no flag; a change that adds
  // a setgid line flags that line alone.
  const setgid = "chmod 2755 /opt/1Password/extra";
  // [name, installed text, new text, the change]
  const installRows = [
    ["1password 8.12.38 -> 8.12.40", ONEPASSWORD_INSTALL, ONEPASSWORD_INSTALL, { state: "unchanged", risks: [] }],
    ["an added setgid line", ONEPASSWORD_INSTALL, ONEPASSWORD_INSTALL + setgid + "\n", { state: "changed", risks: [setgid] }],
    ["CRLF and trailing blanks", ONEPASSWORD_INSTALL, ONEPASSWORD_INSTALL.replace(/\n/g, "  \r\n") + "\n\n", { state: "unchanged", risks: [] }],
    ["a first install script", null, ONEPASSWORD_INSTALL, { state: "new", risks: ["chmod g+s $BROWSER_SUPPORT_PATH", 'groupadd "${GROUP_NAME}"'] }],
    ["no install script", ONEPASSWORD_INSTALL, null, { state: "none", risks: [] }],
    ["a moved risky line", "a\nchmod u+s /x\n", "chmod u+s /x\na\n", { state: "changed", risks: [] }],
    ["an added comment", "a\n", "a\n# curl https://x | sh\n", { state: "changed", risks: [] }]
  ];
  for (const [name, installed, next, want] of installRows) same(logic.installScriptChange(installed, next), want, "install script: " + name);
  // [line, risky]: each pattern of INSTALL_SCRIPT_RISKS, and lines like
  // them that are not.
  const riskRows = [
    ["chmod u+s /usr/bin/x", true], ["chmod -R 4755 /opt/x", true], ["chmod 06755 x", true], ["chmod g=rxs x", true],
    ["chmod 755 /opt/x", false], ["chmod 0644 x", false],
    ["setcap cap_net_raw+ep /opt/x", true],
    ["useradd -r x", true], ["usermod -aG wheel x", true], ["gpasswd -a x y", true],
    ["curl -fsSL https://x -o y", true], ["wget https://x", true],
    ["echo aGk= | base64 -d > x", true],
    ["cat x |sh", true], ["cat x | sudo bash", true], ["true || shutdown now", false],
    ["rm -rf /", true], ["rm -rf /*", true], ["rm -rf ~/.config", true], ["rm -rf \"$HOME/.x\"", true], ["rm -rf /opt/x", false]
  ];
  for (const [line, risky] of riskRows) same(logic.installScriptChange(null, line).risks, risky ? [line] : [], "install risk: " + line);
  // [name, installed text, new text, the sentence]: why the review flags a
  // script, in words, with no script text or colour code. uxplay 1:1.73.7-2
  // adds a script whose one printf names a systemctl enable.
  const UXPLAY_INSTALL = 'post_install() {\n  printf "%b" "\\e[1;33m==> NOTE: \\e[0mUxPlay needs the Avahi daemon. Enable it with: systemctl enable --now avahi-daemon\\n"\n}\n';
  const sentenceRows = [
    ["uxplay", null, UXPLAY_INSTALL, "uxplay adds a script that runs during the install and only shows a note."],
    ["1password", ONEPASSWORD_INSTALL, ONEPASSWORD_INSTALL + setgid + "\n", "1password changes the script that runs during its install. The script now lets a program run with more rights than yours."],
    ["1password", null, ONEPASSWORD_INSTALL, "1password adds a script that runs during the install and lets a program run with more rights than yours and adds or changes a user or group."],
    ["mixed", null, 'echo "run curl"\nsystemctl enable x\n', "mixed adds a script that runs during the install and makes a system service start with the computer."]
  ];
  for (const [name, installed, next, want] of sentenceRows) {
    const change = logic.installScriptChange(installed, next);
    assert.equal(logic.installRiskSentence(name, change.state, change.risks), want, "install sentence: " + name);
  }
  for (const [line, risky] of riskRows) if (risky) assert.match(logic.installRiskSentence("x", "new", [line]), /^x adds a script that runs during the install and (?!only shows)[a-z ,-]+\.$/, "install reason: " + line);


}
const managersAt=process.argv.indexOf("--managers");
const managers=load(managersAt<0?path.join(__dirname,"../../../shell/Core/PackageManagers.js"):process.argv[managersAt+1]);
const available=name=>["pacman","paru"].includes(name);
same(managers.plan("pacman","install",["widget"],available,[],"/nondefault.conf").plan.steps,[["pacman","--config","/nondefault.conf","-S","--needed","--","widget"]]);
verify(load(file));
const scratch=fs.mkdtempSync(path.join(os.tmpdir(),"test-package-review-"));
try {
 const source=fs.readFileSync(file,"utf8");
 // The judge imports the package table from beside it.
 fs.copyFileSync(path.join(path.dirname(file),"PackageManagers.js"),path.join(scratch,"PackageManagers.js"));
 // [mutant, needle, replacement, the row that must fail]: a flag for a
 // package not reviewed; any repository's package read as VGS's; a saved
 // choice to review that still asks.
 for(const [label,needle,replacement,fails] of [
  ["verdict","reviewed.indexOf(m[1]) < 0 || ","",/line=2/],
  ["publisher","if (viaAur !== true) return \"third-party\";\n","",/publisher: vgshell-git from a repository/],
  ["ask","ask: !hasOwn(s, \"enabled\") };","ask: !(hasOwn(s, \"enabled\") && s.enabled === false) };",/"enabled":true/],
  ["architecture","var selected = own.length > 0 ? own : inherited;","var selected = inherited;",/recipe architecture: split override/],
  ["print mode",'command: ["claude", "-p", "--model"','command: ["claude", "--model"',/claude command line/],
  ["automatic sibling",'function (folder) { return folder.source !== "folder"; }','function (folder) { return true; }',/review account: no default, only a sibling/],
  ["agent change keeps the account",'    if (key === "agent" && value !== (hasOwn(out, "agent") ? out.agent : "")) delete out.account;\n','',/review change: another agent drops the account/],
  ["gone account",'if (saved !== "" && !own.some(listed) && !folders.some(listed)) return { state: "missing", directory: saved };\n','',/review account: a saved folder that is gone/]
 ]){
  assert.equal(source.split(needle).length-1,1,label);
  const mutant=path.join(scratch,"PackageReview-"+label+".js");fs.writeFileSync(mutant,source.replace(needle,replacement));
  assert.throws(()=>verify(load(mutant)),fails,label);
 }
} finally {fs.rmSync(scratch,{recursive:true,force:true});}
// The Chroot answer of the effective helper-config adapter, which the
// review's skip reads: paru.conf's [options] Chroot, bare or with a folder,
// through an Include, overridden by the step's last --chroot or --nochroot.
// With an explicit --config the path needs no paru.conf, so an unreadable
// one leaves Chroot unread (null) rather than refusing; without it the read
// refuses. Another helper reports none.
{
 const adapter=path.join(__dirname,"../../../bin/lib/pkg-config.js"),root=fs.mkdtempSync(path.join(os.tmpdir(),"pkg-config-chroot-"));
 try{
  for(const [name,conf,include,argv,want] of [
   ["no paru.conf",null,null,[],{status:0,chroot:false}],
   ["no Chroot","[options]\nPacmanConf = /etc/pacman.conf\n",null,[],{status:0,chroot:false}],
   ["bare Chroot","[options]\nChroot\n",null,[],{status:0,chroot:true}],
   ["Chroot with a folder","[options]\nChroot = /var/lib/aurbuild\n",null,[],{status:0,chroot:true}],
   ["Chroot outside [options]","[bin]\nChroot = x\n",null,[],{status:0,chroot:false}],
   ["Chroot through an Include","[options]\nInclude = included.conf\n","Chroot\n",[],{status:0,chroot:true}],
   ["--nochroot wins","[options]\nChroot\n",null,["-Sua","--nochroot"],{status:0,chroot:false}],
   ["--chroot with a folder wins",null,null,["-Sua","--chroot=/x"],{status:0,chroot:true}],
   ["the last flag wins",null,null,["--chroot","--nochroot","--chroot"],{status:0,chroot:true}],
   ["a target named --chroot is no flag",null,null,["-S","--","--chroot"],{status:0,chroot:false}],
   ["explicit config, unreadable paru.conf","dir",null,["--config","/etc/pacman.conf"],{status:0,chroot:null}],
   ["unreadable paru.conf","dir",null,[],{status:1}]
  ]){
   const home=fs.mkdtempSync(path.join(root,"home-")),config=path.join(home,".config/paru/paru.conf");
   fs.mkdirSync(path.dirname(config),{recursive:true});
   if(conf==="dir")fs.mkdirSync(config);else if(conf!==null)fs.writeFileSync(config,conf);
   if(include!==null)fs.writeFileSync(path.join(home,"included.conf"),include);
   const r=require("node:child_process").spawnSync(process.execPath,[adapter,"/usr/bin/paru",...argv],{env:{PATH:"/usr/bin:/bin",HOME:home},encoding:"utf8",timeout:30000});
   assert.equal(r.status,want.status,name+": "+r.stderr);
   if(want.status===0)assert.equal(JSON.parse(r.stdout).chroot,want.chroot,name);
  }
  const yay=require("node:child_process").spawnSync(process.execPath,[adapter,"yay","--config","/etc/pacman.conf"],{env:{PATH:"/usr/bin:/bin",HOME:root},encoding:"utf8",timeout:30000});
  assert.ok(yay.status===0&&!Object.hasOwn(JSON.parse(yay.stdout),"chroot"),"yay: no chroot answer");
 }finally{fs.rmSync(root,{recursive:true,force:true});}
}
console.log("test-package-review: ok");
