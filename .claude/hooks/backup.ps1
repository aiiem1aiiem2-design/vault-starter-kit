# 백업 훅 — 감시 대상 파일을 수정 전에 _백업/으로 복사한다. 실패하면 편집 자체를 차단(fail-closed).
# ⚠️ 규칙(P0 실측, docs/p0-결과.md): 실행 코드는 전부 try 안에 둘 것 — try 밖 crash는 exit 1이라 차단되지 않는다(fail-open).
# v2(리뷰 반영, docs/전문가리뷰-2026-07-04.md): C1 대소문자·경로 정규화, H1 백업명 충돌 회피, M1 빈 입력 차단, M2 구분자 경계.
$ErrorActionPreference = 'Stop'
try {
  [Console]::OutputEncoding = [Text.Encoding]::UTF8   # -NoProfile 환경에서 차단 메시지 한글 깨짐 방지
  $reader = New-Object IO.StreamReader([Console]::OpenStandardInput(), [Text.Encoding]::UTF8)  # 한글 경로 JSON cp949 깨짐 방지
  $hookInput = $reader.ReadToEnd() | ConvertFrom-Json
  if (-not $hookInput) { throw '훅 입력이 비어 있음' }            # M1: 빈 stdin은 "경로 없음"과 다르다 — 차단
  $filePath = $hookInput.tool_input.file_path
  if (-not $filePath) { exit 0 }                    # 파일 경로 없는 호출 → 통과
  $vault = $hookInput.cwd
  if (-not $vault) { throw '훅 입력에 cwd 없음' }
  # C1·M2: 전체 경로 정규화 + 대소문자 무시 비교 + 구분자 경계 강제 (c:\ vs C:\ 우회 차단)
  $fpFull = [IO.Path]::GetFullPath($filePath)
  $vaultPrefix = [IO.Path]::GetFullPath($vault).TrimEnd('\','/') + [IO.Path]::DirectorySeparatorChar
  $rel = $fpFull
  if ($fpFull.StartsWith($vaultPrefix, [System.StringComparison]::OrdinalIgnoreCase)) {
    $rel = $fpFull.Substring($vaultPrefix.Length)
  }
  $watched = @('0_받은것','1_정리된것','_설정','CLAUDE.md')
  $hit = $false
  foreach ($w in $watched) { if ($rel -like "$w*") { $hit = $true; break } }   # -like = 대소문자 무시
  if (-not $hit) { exit 0 }                         # 감시 대상 아님 → 통과
  if ($rel -like '1_정리된것*_백업*') { exit 0 }    # 백업 폴더 자체는 재백업 안 함
  if (-not (Test-Path -LiteralPath $fpFull)) { exit 0 }  # 신규 파일 생성 → 백업 불필요
  $day = Get-Date -Format 'yyyy-MM-dd'
  $time = Get-Date -Format 'HHmmss'
  $backupDir = Join-Path $vault ("1_정리된것\_백업\" + $day)
  New-Item -ItemType Directory -Force -Path $backupDir | Out-Null
  $name = [IO.Path]::GetFileNameWithoutExtension($fpFull)
  $ext = [IO.Path]::GetExtension($fpFull)
  $dest = Join-Path $backupDir ($name + '_' + $time + $ext)
  $n = 2                                            # H1: 같은 초 재편집 시 이전 사본 덮어쓰기 금지
  while (Test-Path -LiteralPath $dest) {
    $dest = Join-Path $backupDir ($name + '_' + $time + '_' + $n + $ext)
    $n++
  }
  Copy-Item -LiteralPath $fpFull -Destination $dest -Force
  if (-not (Test-Path -LiteralPath $dest)) { throw '백업 사본이 만들어지지 않음' }
  exit 0
} catch {
  [Console]::Error.WriteLine('[백업 훅] 실패: ' + $_.Exception.Message + ' — 안전을 위해 이 편집을 차단합니다')
  exit 2                                            # PreToolUse exit 2 = 도구 호출 차단
}
