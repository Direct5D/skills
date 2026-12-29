# Windows PowerShell 검색 절차

## 연결 확인

Windows의 사용자 세션에서 실행한다. ES와 Everything 본체의 버전은 별개다. 예제의 경로와 조건은 요청에 맞게 바꾼다.

~~~powershell
$es = (Get-Command es.exe -CommandType Application -ErrorAction Stop).Source
& $es -version
& $es -get-everything-version
& $es -help
~~~

실행 파일 위치를 확인하고 출처가 불분명한 사본은 실행하지 않는다. 이름 있는 인스턴스는 실제 이름을 확인해 매번 `-instance 이름`을 넣는다. 인덱스 로딩 대기용 `-timeout 3000`은 전체 검색 제한 시간이 아니다. ES 종료 직후 `$LASTEXITCODE`를 본다. 6은 옵션 오류, 7·8은 IPC 문제, 9는 `-no-result-error` 사용 시 일치 없음이다. 결과가 비면 연결 상태, 인덱스 포함 여부, 드라이브 연결, 알려진 파일 검색을 확인한다. 임의 재인덱싱·설정 변경은 하지 않는다.

## 명령 조립

요청을 실행 문자열로 붙이지 말고 직접 고른 옵션과 값 배열을 사용한다. 입력의 선행 대시·슬래시, 인용부호, 연산자, 와일드카드를 검토한다. 사용자나 파일에서 받은 원문을 옵션으로 넘기지 않는다. 공백은 AND, `|`는 OR, `!`는 제외, `< >`는 그룹이다. 경로는 별도 인수로 전달한다. 범위 안의 결과인지 다시 검사한다.

~~~powershell
$root = 'D:\업무 자료'
$skip = @('!\$RECYCLE.BIN\','!\EverythingFileManager\')
$base = @('-timeout','3000','-path',$root,'/a-d') + $skip
$filters = @('ext:pdf;docx;hwpx','dm:30days','<계약|견적|proposal>')
& $es @base -get-result-count @filters
& $es @base -get-total-size @filters
& $es @base -n 20 -sort date-modified-descending -full-path -size -dm -json -cp 65001 @filters
~~~

`-path`를 두 번 쓰면 두 폴더에 모두 속한 파일만 찾으므로 결과가 없다. 여러 폴더는 폴더마다 따로 검색해 합친다. 중복은 [두 폴더 비교](v15.md#두-폴더-비교)를 따른다.

`-path`는 하위 트리, `-parent`는 직계 자식, `/ad`는 폴더, `/a-d`는 파일이다. 폴더 검색에 위 파일 전용 배열을 재사용하지 않는다. `$skip`은 휴지통과 이 스킬의 기록·백업을 제외하며 모든 일반 검색에 넣는다. 결과 경로에 `\$RECYCLE.BIN\`이 남아 있지 않은지도 확인한다. 사용자가 휴지통이나 복구 자료를 조회할 때만 뺀다. 옵션은 설치 버전 도움말에서 확인한다. JSON을 제공하지 않으면 CSV 또는 경로 줄 단위 출력을 사용한다. PowerShell에서 UTF-8 디코딩과 한글 경로를 먼저 검증한다. JSON 필드와 날짜 표현을 샘플로 확인하고 정리 직전에는 `Get-Item -LiteralPath`로 재조회한다.

~~~powershell
& $es -path $root /ad @skip 'empty:' -n 20
& $es @base 'size:>500mb' -sort size-descending -size -n 20
& $es @base 'dm:7days' -sort date-modified-descending -dm -n 20
& $es @base 'dc:today' -n 20
$cutoff = (Get-Date).Date.AddYears(-3).ToString('yyyy-MM-dd')
& $es @base "dm:<$cutoff" -get-result-count
& $es @base '<package.json|pyproject.toml|Cargo.toml|go.mod|*.sln>' '!node_modules\' -n 20
~~~

프로젝트는 실제 마커 이름과 매니페스트를 확인하고 폴더별로 묶는다. 의존성·빌드·가상환경과 저장소 루트를 구별한다. 대량 조회는 지원 시 `-viewport-offset 0 -viewport-count 20`부터 고정 정렬로 페이지를 넘긴다. `-n 20`과 함께 써 전체를 잘라내지 않는다. 페이지 사이 변경·중복·누락에 유의하고 전체 건수를 대조한다.

## 기억이 불분명한 문서 찾기

예를 들어 “봄에 받은 장기 기억 관련 논문”은 받은 날짜와 실제 수정일이 다를 수 있다. 사용자가 말한 봄의 연도와 지역, 다운로드 경로를 확인하고 추정 조건은 검색 실패 시 완화한다.

~~~powershell
& $es @base 'ext:pdf;docx;md' '<memory|기억|메모리|agent>' -n 20
& $es @base 'ext:pdf;docx;md' 'content:memory' -n 20
& $es @base 'ext:pdf;docx;md' 'content:기억' -n 20
~~~

두 번째부터는 의미 없는 파일명도 찾도록 이름 조건을 제거했다. 후보가 많으면 날짜·하위 폴더로 먼저 좁힌다. `-n`은 반환 건수 제한이므로 본문 스캔 비용까지 제한한다고 가정하지 않는다. 제목·목차·짧은 근거를 직접 확인한 후 신뢰도 순으로 제시한다. 문장 의미 검색은 AI가 동의어를 확장하고 후보를 읽어 판단한다.

텍스트·코드는 필요하면 설치된 ripgrep을 후보 경로에만 사용한다. PDF·Office는 설치된 IFilter에 따라 누락될 수 있다. HWP/HWPX·표·슬라이드는 가능한 로컬 파서로, 스캔 PDF·이미지는 사용 가능한 OCR로 보완한다. 매크로 실행·외부 업로드·자동 다운로드를 피한다. 암호화, 텍스트 추출 실패, 온라인 전용 항목은 미검사로 보고한다.

공식 문서 [ES 옵션](https://www.voidtools.com/support/everything/command_line_interface/) · [검색 문법](https://www.voidtools.com/support/everything/searching/)
