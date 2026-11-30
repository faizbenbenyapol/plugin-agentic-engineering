#!/usr/bin/env bash
# ด่านอันตราย (PreToolUse): ดักคำสั่ง Bash และเครื่องมือ MCP ที่ทำข้อมูล โค้ด หรือระบบของคนอื่นพังได้
# ask = Claude Code หยุดให้ผู้ใช้กดอนุญาตเอง, deny = ปิดกั้น ให้ผู้ใช้รันเองถ้าจำเป็นจริง
# ปิดได้ด้วย env AGENTIC_GUARD=off ตอนเปิด Claude Code (AI ตั้งค่านี้จากในคำสั่งของตัวเองไม่ได้)
# ไม่เขียนไฟล์ ไม่เรียกเครือข่าย ถ้าอ่าน input ไม่ออกจะปล่อยผ่าน เพื่อไม่ให้ทุกคำสั่งค้าง

[ "${AGENTIC_GUARD:-on}" = "off" ] && exit 0
input=$(cat)

# ดึงค่าจาก JSON ที่ Claude Code ส่งมา: $1 = tool (ชื่อเครื่องมือ) หรือ body (คำสั่ง หรือ tool_input ทั้งก้อน)
# ไม่เอาช่อง description ที่ AI เขียนเอง จะได้ไม่ติดด่านเพราะคำในคำอธิบาย
field() {
  if command -v jq >/dev/null 2>&1; then
    if [ "$1" = tool ]; then printf '%s' "$input" | jq -r '.tool_name // empty' 2>/dev/null
    else printf '%s' "$input" | jq -r 'if (.tool_input.command|type) == "string" then .tool_input.command else (.tool_input|tostring) end' 2>/dev/null; fi
    return
  fi
  if command -v python3 >/dev/null 2>&1; then
    printf '%s' "$input" | python3 -c 'import sys, json
d = json.load(sys.stdin)
t = d.get("tool_input") or {}
if sys.argv[1] == "tool": print(d.get("tool_name", ""))
elif isinstance(t, dict) and isinstance(t.get("command"), str): print(t["command"])
else: print(json.dumps(t, ensure_ascii=False))' "$1" 2>/dev/null
    return
  fi
  if command -v node >/dev/null 2>&1; then
    printf '%s' "$input" | node -e 'let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{const d=JSON.parse(s),t=d.tool_input||{};
console.log(process.argv[1]==="tool"?(d.tool_name||""):(typeof t.command==="string"?t.command:JSON.stringify(t)))})' "$1" 2>/dev/null
    return
  fi
  # ไม่มีทั้งสามตัว: ดึงด้วย grep/sed ถ้าดึงคำสั่งไม่ได้ ให้ตรวจ JSON ทั้งก้อน (ผิดไปทางถามเกิน ไม่ใช่ปล่อยหลุด)
  if [ "$1" = tool ]; then
    printf '%s' "$input" | grep -Eo '"tool_name"[[:space:]]*:[[:space:]]*"[^"]*"' | head -1 | sed 's/.*"\([^"]*\)"$/\1/'
  else
    c=$(printf '%s' "$input" | grep -Eo '"command"[[:space:]]*:[[:space:]]*"([^"\\]|\\.)*"' | head -1 | sed -e 's/^"command"[[:space:]]*:[[:space:]]*"//' -e 's/"$//' -e 's/\\"/"/g' -e 's/\\\\/\\/g')
    if [ -n "$c" ]; then printf '%s' "$c"; else printf '%s' "$input"; fi
  fi
}

tool=$(field tool)
cmd=$(field body | tr '\n\r\t' '   ')
[ -z "$cmd" ] && exit 0

emit() {
  printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"%s","permissionDecisionReason":"ด่านอันตราย (agentic-engineering): %s"}}\n' "$1" "$2"
  exit 0
}
# คำสั่งที่มี heredoc (<<) มักเป็นการเขียนไฟล์ที่ข้อความแค่พูดถึงคำสั่งอันตราย จึงลดจากปิดกั้นเป็นถาม ผู้ใช้ยังต้องกดอนุญาตเอง
deny() {
  case "$cmd" in
    *'<<'*) emit ask "$1 (เจอในคำสั่งที่มี heredoc อาจเป็นแค่ข้อความในไฟล์ ตรวจให้แน่ก่อน)" ;;
  esac
  emit deny "$1 คำสั่งนี้ถูกปิดกั้น ถ้าจำเป็นจริง ให้ผู้ใช้อ่านการ์ดด่านแล้วรันเองนอก Claude"
}
ask()  { emit ask "$1 ดูการ์ดด่านในแชทก่อน แล้วค่อยกดอนุญาตถ้าตรงกับที่ตกลงไว้"; }
m()  { printf '%s' "$cmd" | grep -Eq -- "$1"; }   # ตรงตัวพิมพ์ ใช้กับคำสั่ง shell
mi() { printf '%s' "$cmd" | grep -Eiq -- "$1"; }  # ไม่สนตัวพิมพ์ ใช้กับ SQL
S='[[:space:]]+'
C='(^|[;&|(`]|[[:space:]])'   # จุดเริ่มคำสั่ง: ต้นบรรทัด หลังตัวคั่น หรือหลังช่องว่าง

# ---------- 🔴 ปิดกั้น ----------
m "${C}rm${S}(-[[:alnum:]-]+${S})*(/|~|\\\$HOME|\\\$\\{HOME\\})/?\\*?([[:space:];&|\"]|$)" && deny "ลบทั้งเครื่องหรือทั้งโฟลเดอร์ home"
m "${C}(mkfs(\\.[[:alnum:]]+)?|diskutil${S}(erase|zero|partition)|format${S}[A-Za-z]:)" && deny "ล้างหรือฟอร์แมตดิสก์"
m "${C}dd${S}.*of=/dev/" && deny "เขียนทับอุปกรณ์ดิสก์โดยตรง"
m "git${S}(commit|push|merge|rebase|am|cherry-pick|revert|pull)${S}[^;&|]*--no-verify" && deny "--no-verify ข้ามการตรวจของทีม ผิดกติกาของด่าน"

# ---------- 🟠 ฐานข้อมูลและข้อมูล ----------
mi "(^|[^[:alnum:]_])drop${S}(table|database|schema|index|view|column|collection|user|role|owned)([^[:alnum:]_]|$)" && ask "SQL DROP ลบโครงสร้างหรือข้อมูลถาวร"
mi "(^|[^[:alnum:]_])truncate${S}" && ask "TRUNCATE ล้างข้อมูลทั้งตารางหรือไฟล์"
mi "(^|[^[:alnum:]_])delete${S}from${S}" && ask "SQL DELETE ลบข้อมูล"
mi "(^|[^[:alnum:]_])update${S}[^[:space:]]+${S}set${S}" && ask "SQL UPDATE แก้ข้อมูลหลายแถวได้"
mi "(^|[^[:alnum:]_])alter${S}(table|database|schema)" && ask "SQL ALTER เปลี่ยน schema"
mi "(dropDatabase|dropCollection|deleteMany|\\.drop\\(|flushall|flushdb)" && ask "คำสั่งล้างข้อมูลใน MongoDB หรือ Redis"
mi "(accept-data-loss|force-reset|synchronize[\"']?[[:space:]]*[:=][[:space:]]*true)" && ask "คำสั่งยอมให้ข้อมูลหายเพื่อบังคับ schema"
mi "prisma${S}(migrate${S}(dev|reset|deploy|resolve)|db${S}(push|execute|seed))" && ask "Prisma migrate หรือ db push เปลี่ยนฐานข้อมูล"
mi "(rails|rake)${S}db:(drop|reset|migrate|rollback|schema:load|seed|setup|truncate_all|purge|prepare)" && ask "Rails เปลี่ยนหรือล้างฐานข้อมูล"
mi "manage\\.py${S}(migrate|flush|sqlflush|reset_db|loaddata)" && ask "Django migrate หรือ flush ฐานข้อมูล"
mi "(sequelize(-cli)?${S}db:(migrate|drop|seed)|knex${S}(migrate|seed):|typeorm[^[:space:]]*${S}(migration:(run|revert)|schema:(drop|sync))|mikro-orm${S}(migration|schema):)" && ask "ORM ของ Node เปลี่ยนฐานข้อมูล"
mi "(alembic${S}(upgrade|downgrade|stamp)|flyway${S}(migrate|clean|repair|undo)|liquibase${S}(update|rollback|drop-?all)|artisan${S}(migrate|db:(wipe|seed))|drizzle-kit${S}(push|migrate|drop)|diesel${S}(migration|database)${S}(run|redo|revert|reset)|goose${S}.*(up|down|reset|redo)|supabase${S}(db${S}(reset|push)|migration${S}(up|repair)))" && ask "เครื่องมือ migration เปลี่ยนฐานข้อมูล"
m "(npm|pnpm|yarn|bun)${S}(run${S})?[^[:space:]]*(migrat|db:|seed|reset)" && ask "สคริปต์ของโปรเจกต์ที่น่าจะเปลี่ยนฐานข้อมูล"
if m "${C}(psql|mysql|mariadb|mongosh|mongo|redis-cli|sqlcmd|cqlsh)${S}" ; then
  m "(-h|--host|-H|://)" && ! m "(-h|--host|-H)[[:space:]=]*(localhost|127\\.0\\.0\\.1|::1)|://([^@/[:space:]]*@)?(localhost|127\\.0\\.0\\.1)" && ask "เชื่อมต่อฐานข้อมูลที่ไม่ใช่ในเครื่อง ถือว่าเป็นของจริงจนกว่าจะพิสูจน์ได้"
  m "(${S}-f${S}|${S}<${S}|--file)" && ask "รันไฟล์ SQL ทั้งไฟล์"
fi

# ---------- 🟠 git ----------
m "git${S}push(${S}[^;&|]*)?${S}(-f|--force|--force-with-lease[^[:space:]]*|--mirror|--delete|-d)([[:space:]]|$)" && ask "git push แบบบังคับหรือลบ branch บน remote"
m "git${S}push${S}[^[:space:];&|]+${S}:[^[:space:]]" && ask "git push ลบ branch บน remote"
m "git${S}push(${S}[^;&|[:space:]]+)*${S}(\\+)?(HEAD:)?(refs/heads/)?(main|master|develop|dev|production|prod|release[^[:space:]]*|staging)([[:space:];&|]|$)" && ask "push เข้า branch หลักหรือ branch ที่ใช้ร่วม"
m "git${S}reset${S}([^;&|]*${S})?--(hard|merge|keep)" && ask "git reset --hard ทิ้งงานที่ยังไม่ commit"
m "git${S}clean${S}(-[[:alnum:]]*${S})*-[[:alnum:]]*f" && ! m "git${S}clean${S}(-[[:alnum:]]*${S})*-[[:alnum:]]*n" && ask "git clean ลบไฟล์ที่ยังไม่ track ทิ้งถาวร"
m "git${S}(checkout|restore)${S}([^;&|]*${S})?(--${S})?\\.([[:space:];&|]|$)" && ask "ทิ้งการแก้ทั้งโฟลเดอร์"
m "git${S}stash${S}(drop|clear)" && ask "ลบ stash ทิ้ง"
m "git${S}branch${S}([^;&|]*${S})?(-D|--delete${S}--force|--force${S}--delete|-d${S}-f)([[:space:]]|$)" && ask "ลบ branch แบบบังคับ"
m "git${S}rebase([[:space:]]|$)" && ! m "git${S}rebase${S}--(abort|continue)" && ask "git rebase เขียนประวัติใหม่"
m "git${S}(filter-branch|filter-repo|replace|update-ref${S}-d|reflog${S}(expire|delete)|gc${S}.*--prune)" && ask "แก้หรือลบประวัติ git"

# ---------- 🟠 ไฟล์และเครื่อง ----------
safe_rm="${C}rm${S}(-[[:alnum:]]+${S})*(((\\./)?(node_modules|dist|build|out|\\.next|\\.nuxt|\\.svelte-kit|coverage|target|__pycache__|\\.pytest_cache|\\.turbo|\\.cache|\\.parcel-cache)/?|/tmp/[^[:space:];&|]+)${S}?)+([;&|]|$)"
m "${C}rm${S}(-[[:alnum:]]+${S})*-[[:alnum:]]*[rRf]" && ! m "$safe_rm" && ask "rm แบบ -r หรือ -f ลบถาวร ไม่ผ่านถังขยะ"
m "(find${S}.*-delete|xargs${S}([^;&|]*${S})?rm${S}|${C}shred${S})" && ask "ลบไฟล์ทีละหลายไฟล์"
m "${C}sudo${S}" && ask "sudo รันด้วยสิทธิ์ผู้ดูแลเครื่อง"
m "${C}(chmod|chown)${S}(-R|--recursive)" && ask "เปลี่ยนสิทธิ์ไฟล์ทั้งโฟลเดอร์"
m "(curl|wget)${S}[^|]*\\|[[:space:]]*(sudo${S})?(ba|z)?sh" && ask "ดาวน์โหลดสคริปต์แล้วรันทันที"
m "${C}(crontab${S}-r|systemctl${S}(stop|disable|mask))" && ask "แก้ service หรือ cron ของเครื่อง"

# ---------- 🟠 dependency ----------
m "${C}(npm|pnpm|yarn|bun)${S}(install|i|add|remove|rm|uninstall|un|update|up|upgrade)${S}([^;&|]*${S})?[^-[:space:];&|]" && ask "เพิ่ม ลบ หรืออัปเกรด dependency"
m "${C}npm${S}(audit${S}fix|install${S}.*--force)" && ask "npm แก้ dependency อัตโนมัติแบบบังคับ"
m "${C}(npm|pnpm|yarn|bun)${S}(update|up|upgrade)([[:space:];&|]|$)" && ask "อัปเกรด dependency ทั้งโปรเจกต์"
m "${C}(pip3?|uv${S}pip)${S}install${S}([^;&|]*${S})?[^-[:space:];&|]" && ! m "${C}(pip3?|uv${S}pip)${S}install${S}(-r|--requirement|-e${S}\\.)" && ask "ติดตั้ง package ของ Python เพิ่ม"
m "${C}(pip3?${S}uninstall|uv${S}(add|remove)|poetry${S}(add|remove|update|lock)|pipenv${S}(uninstall|update)|cargo${S}(add|remove|update|install)|go${S}(get|install)${S}|composer${S}(require|remove|update)|bundle${S}(add|update|remove)|gem${S}install|brew${S}(install|uninstall|upgrade)|apt(-get)?${S}(install|remove|purge)|dotnet${S}(add|remove)${S}.*package)" && ask "เพิ่ม ลบ หรืออัปเกรด dependency หรือโปรแกรมในเครื่อง"

# ---------- 🟠 deploy และ infra ----------
m "${C}(terraform|tofu)${S}(apply|destroy|import|taint|untaint|state${S}(rm|mv|push)|force-unlock)" && ask "Terraform เปลี่ยน infra จริง"
m "${C}(pulumi${S}(up|destroy|refresh|cancel)|cdk${S}(deploy|destroy)|serverless${S}(deploy|remove)|sls${S}(deploy|remove))" && ask "deploy หรือรื้อ infra"
m "${C}kubectl${S}([^;&|]*${S})?(apply|delete|replace|patch|scale|rollout|drain|cordon|edit|create|set|label|annotate|exec)([[:space:]]|$)" && ask "kubectl เปลี่ยน cluster"
m "${C}helm${S}(install|upgrade|uninstall|delete|rollback)" && ask "Helm เปลี่ยน cluster"
m "${C}aws${S}[^;&|]*${S}(delete[^[:space:]]*|remove[^[:space:]]*|terminate[^[:space:]]*|put[^[:space:]]*|update[^[:space:]]*|create[^[:space:]]*|rm|mv|sync|deploy|invoke|run-instances)([[:space:]]|$)" && ask "AWS CLI เปลี่ยนของบนคลาวด์"
m "${C}(gcloud|az)${S}[^;&|]*${S}(delete|deploy|update|create|set|remove|reset|add-iam-policy-binding)([[:space:]]|$)" && ask "คลาวด์ CLI เปลี่ยนของบนคลาวด์"
m "${C}gsutil${S}(-m${S})?(rm|rsync|mv)" && ask "แก้หรือลบไฟล์บน Cloud Storage"
m "${C}(vercel${S}([^;&|]*${S})?(--prod|deploy|remove|rm|env)|netlify${S}deploy|firebase${S}(deploy|firestore:delete|database:remove)|(fly|flyctl)${S}(deploy|destroy|secrets|scale)|heroku${S}|railway${S}(up|down|variables))" && ask "deploy หรือแก้แอปที่รันจริง"
m "${C}docker${S}(system${S}prune|volume${S}(rm|prune)|image${S}prune|rm${S}-f|push)|docker(-|${S})compose${S}down${S}([^;&|]*${S})?(-v|--volumes)" && ask "ลบ volume หรือ push image (ข้อมูลใน volume หายถาวร)"
m "${C}(npm|pnpm|yarn)${S}publish" && ask "publish package สู่สาธารณะ"
m "${C}gh${S}(pr${S}merge|release${S}(create|delete)|repo${S}(delete|archive|edit|rename)|secret|variable|workflow${S}run|api${S}[^;&|]*(-X|--method)${S}?(DELETE|PUT|PATCH|POST))" && ask "gh เปลี่ยนของบน GitHub"

# ---------- 🟠 ความลับ ----------
if m "${C}(cat|less|more|head|tail|bat|nl|strings|type|grep${S}[^;&|]*)${S}([^;&|]*${S})?[^[:space:];&|]*(\\.env([.][^[:space:]]+)?|id_rsa|id_ed25519|\\.aws/credentials|\\.npmrc|\\.pypirc|\\.netrc|\\.pem|\\.key)([[:space:];&|]|$)"; then
  m "\\.env\\.(example|sample|template|dist|defaults)" || ask "อ่านไฟล์ที่น่าจะมีความลับ ห้ามแสดงค่าในแชท"
fi
m "${C}(printenv|env)[[:space:]]*([;&|]|$)" && ask "พิมพ์ตัวแปรแวดล้อมทั้งหมด อาจมีความลับ"
m "echo${S}[^;&|]*\\\$\\{?[A-Za-z_]*(KEY|TOKEN|SECRET|PASSWORD|PASSWD)" && ask "พิมพ์ค่าที่น่าจะเป็นความลับ"

# ---------- 🟠 เครื่องมือ MCP ----------
case "$tool" in
  mcp__*)
    printf '%s' "$tool" | grep -Eiq "(delete|drop|truncate|destroy|remove|purge|wipe|reset|apply_migration|deploy|merge|publish|send|execute_sql|run_sql)" && ask "เครื่องมือ $tool อาจลบ เปลี่ยน หรือส่งของจริงออกไป"
    ;;
esac

exit 0
