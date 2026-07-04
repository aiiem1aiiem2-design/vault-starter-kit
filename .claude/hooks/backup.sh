#!/bin/bash
# 백업 훅(macOS) — 감시 대상 파일을 수정 전에 _백업/으로 복사한다. 실패하면 편집 자체를 차단(fail-closed).
# ⚠️ 규칙(Windows판 p0 실측과 동일 원칙): 통과 조건만 exit 0, 그 외 모든 실패는 exit 2(PreToolUse 차단).
# 의존성: macOS 내장만 사용(bash·osascript). 추가 설치 불필요.
# v2(리뷰 반영): H2 대소문자 무시 매칭(APFS 비구분 대응), H1 백업명 충돌 회피.
set -u
fail() { echo "[백업 훅] 실패: $1 — 안전을 위해 이 편집을 차단합니다" >&2; exit 2; }
lc() { printf '%s' "$1" | tr 'A-Z' 'a-z'; }          # ASCII만 소문자화(한글 무변형) — APFS 대소문자 비구분 대응

input=$(cat) || fail "stdin 읽기 실패"

# JSON 파싱은 macOS 내장 JXA(osascript)로 — 한글 경로·이스케이프 안전. 빈/깨진 입력은 JSON.parse가 예외 → 차단.
parsed=$(printf '%s' "$input" | osascript -l JavaScript -e '
ObjC.import("Foundation");
function run() {
  const data = $.NSFileHandle.fileHandleWithStandardInput.readDataToEndOfFile;
  const s = $.NSString.alloc.initWithDataEncoding(data, $.NSUTF8StringEncoding).js;
  const j = JSON.parse(s);
  const fp = (j.tool_input && j.tool_input.file_path) || "";
  const cwd = j.cwd || "";
  return fp + "\n" + cwd;
}') || fail "JSON 파싱 실패"

file_path=$(printf '%s\n' "$parsed" | sed -n '1p')
vault=$(printf '%s\n' "$parsed" | sed -n '2p')

[ -n "$file_path" ] || exit 0                    # 파일 경로 없는 호출 → 통과
[ -n "$vault" ] || fail "훅 입력에 cwd 없음"

# H2: 접두사 판정·감시 매칭 모두 소문자 사본으로 (경로 원본은 그대로 사용)
fp_lc=$(lc "$file_path")
vault_lc=$(lc "$vault")
rel="$file_path"
case "$fp_lc" in
  "$vault_lc"/*) rel="${file_path:$((${#vault}+1))}" ;;
esac
rel_lc=$(lc "$rel")

case "$rel_lc" in
  1_정리된것*_백업*) exit 0 ;;                    # 백업 폴더 자체는 재백업 안 함
  0_받은것*|1_정리된것*|_설정*|claude.md*) : ;;    # 감시 대상 → 계속
  *) exit 0 ;;                                   # 감시 대상 아님 → 통과
esac

[ -e "$file_path" ] || exit 0                    # 신규 파일 생성 → 백업 불필요

day=$(date +%Y-%m-%d) || fail "날짜 계산 실패"
tstamp=$(date +%H%M%S) || fail "시각 계산 실패"
backup_dir="$vault/1_정리된것/_백업/$day"
mkdir -p "$backup_dir" || fail "백업 폴더 생성 실패"

base=$(basename "$file_path")
name="$base"; ext=""
case "$base" in
  ?*.*) name="${base%.*}"; ext=".${base##*.}" ;;
esac
dest="$backup_dir/${name}_${tstamp}${ext}"
n=2                                              # H1: 같은 초 재편집 시 이전 사본 덮어쓰기 금지
while [ -e "$dest" ]; do
  dest="$backup_dir/${name}_${tstamp}_${n}${ext}"
  n=$((n+1))
done
cp -p "$file_path" "$dest" || fail "복사 실패"
[ -e "$dest" ] || fail "백업 사본이 만들어지지 않음"
exit 0
