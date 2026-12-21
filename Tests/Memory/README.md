# TeXwing AppKit 메모리 비교

이 실험은 macOS의 별도 로컬 실행 파일 두 개에서 동일한 AppKit 코드와 Spotlight 검색 로직을 실행한다. 두 실행 파일은 수식 엔진과 그 의존성만 다르다. 실제 사용자가 실행 중인 앱의 프로세스, Spotlight 시스템 UI, 보조 서비스는 측정하지 않는다.

## 재현 방법

Apple Silicon, macOS 26 이상과 Swift 개발 환경, Python 3가 필요하다. 일반 빌드로 준비한 Sparkle 2.11.0이 프로젝트의 .build에 있어야 한다. 프로젝트 루트에서 아래 명령을 실행한다. 기준 엔진은 1.0.1의 소스와 사본으로 보존한 Math.js를 사용한다. 앱 번들에는 두 파일을 포함하지 않는다. 기존 측정값을 보존하기 위해 별도 디렉터리에서 실행한다.

~~~sh
bash build.sh
PROJECT="$PWD"
WORK="$(mktemp -d)"
cp -R Tests/Memory/. "$WORK/"
cp XcodeResources/Math.js "$WORK/baseline/"
cd "$WORK"
bash build.sh "$PROJECT" "$WORK/baseline" js
bash build.sh "$PROJECT" "$WORK/baseline" rust "$PROJECT/.build/native/libtexwing_core.a"
python3 compare.py
cat medians.csv
~~~

## 측정 절차

- 공통 소스는 프로젝트의 Sources 폴더에서 가져온다. JS 실행 파일은 1.0.1의 Engine.swift와 Math.js를 사용한다. Rust 실행 파일은 현재 Engine.swift와 정적 라이브러리를 사용한다. 둘 다 swiftc의 -O, -whole-module-optimization, TEST_INTENTS로 컴파일한다.
- 시나리오 두 개를 엔진별 5회씩, 총 20회 별도 프로세스에서 순차 실행한다. 각 회차마다 두 엔진의 순서를 바꾼다. 각 프로세스는 NSApplication.shared를 초기화하고 기본 수학체 설정을 확인한다. 이벤트 루프, 앱 델리게이트, 화면에 표시하는 창, 단축키 등록, 업데이트 확인과 클립보드 접근은 사용하지 않는다.
- mixed 경로는 대표 수식 10개를 한 글자씩 입력한 상태 90개에 대해 SpotlightMath.search를 호출한다. 반환 후보 수를 기록하고 완성된 10개 수식의 첫 결과와 패널 미생성을 확인한다. 이후 같은 프로세스에서 직접 입력 경로도 검사한다.
- direct 경로는 Spotlight 검색을 생략한다. 두 경로 모두 Palette를 한 번 생성한 뒤 입력값과 controlTextDidChange를 이용해 90단계 입력을 5회 반복한다. 매 단계 실제 내용 뷰의 레이아웃을 갱신한다. 완성된 수식마다 결과 텍스트를 검사하고 창이 보이지 않는 상태인지 확인한다. 각 입력은 autoreleasepool 안에서 실행한다.
- samples.csv의 원자료는 현재 프로세스의 task_vm_info.phys_footprint 바이트 값이다. base, spotlight90, palette90, palette450은 해당 단계 뒤 100ms 대기 후 측정했다. spotlight_idle과 palette_idle은 직전 표본에서 추가로 1초 대기한 시점이다. direct 경로의 Spotlight 열 0은 단계 생략을 의미한다. hits는 Spotlight 제안 개수 총합이다.
- medians.csv는 10⁶바이트를 1MB로 계산한다. difference_of_medians_MB는 두 중앙값의 차이이며 paired_difference_median_MB는 회차별 차이의 중앙값이다. 이 수치는 테스트 프로세스 기준이며 실제 앱, 창의 렌더링과 시스템 보조 프로세스까지 포함한 메모리 절감량을 보장하지 않는다.
