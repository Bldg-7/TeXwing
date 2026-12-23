# TeXwing

TeXwing은 LaTeX를 유니코드로 실시간 변환하는 macOS 메뉴 막대 앱입니다. 수식 편집기가 없는 메신저나 메모 앱에도 복사한 기호를 그대로 붙여넣을 수 있습니다. 입력한 수식과 변환 결과는 Mac에서 처리합니다.

| 입력 | 복사되는 텍스트 |
| --- | --- |
| `f(x) \in \mathbb{R}` | 𝑓(𝑥) ∈ ℝ |
| `\alpha` | 𝛼 |
| `\infty` | ∞ |

## 설치

Apple Silicon Mac과 macOS 26 이상이 필요합니다. [GitHub Releases](https://github.com/Bldg-7/TeXwing/releases)에서 앱 ZIP을 내려받아 압축을 풀고 TeXwing.app을 응용 프로그램 폴더에 넣습니다. 앱 ZIP이 없는 경우 아래 개발용 빌드 안내를 참고하세요.

## 수식 창

1. TeXwing.app을 실행하고 메뉴 막대에서 함수 기호를 클릭하거나 기본 단축키 ⌥Space를 누릅니다. 앱은 백그라운드에서 시작하고 수식 창을 자동으로 띄우지 않습니다.
2. `f(x) \in \mathbb{R}`를 입력하면 `𝑓(𝑥) ∈ ℝ`이 표시됩니다. Return으로 복사한 다음 원하는 앱에 ⌘V로 붙여넣으세요.
3. 메뉴 막대 아이콘을 우클릭하거나 수식 창의 더 보기(…)를 누르면 **설정…**과 **종료**가 표시됩니다.

### 변환 결과와 안내

수식 창의 결과 바로 아래에 안내가 한 줄로 표시됩니다. 여러 건이면 오류를 먼저 표시하고, 마우스를 올리면 전체 내용을 볼 수 있습니다.

| 상태 | 입력 예시 | 처리 |
| --- | --- | --- |
| 정상 | `A_{x2}` | `𝐴ₓ₂`를 복사합니다. |
| 경고 | `A_{dfg}+B_x` | `𝐴_{dfg} + 𝐵ₓ`처럼 표현할 수 없는 첨자 전체를 원문으로 남기고 복사합니다. |
| 오류 | `x}`, `\unknown`, `\frac{}{2}` | 빨간색으로 원인을 표시하고 복사와 자동 붙여넣기를 막습니다. |
| 입력 중 | `\al`, `A_{`, `\frac{1}` | 입력을 이어 갈 수 있습니다. 이 상태로 복사를 시도하면 필요한 내용을 안내합니다. |

일반 텍스트로 표현할 수 없는 여러 글자 위의 화살표나 주석, 일부 환경도 원문으로 보존합니다. `\overset{def}{=}`처럼 대응 기호가 있으면 `≝`로 변환합니다. TeXwing은 전체 LaTeX 문서를 조판하거나 임의의 패키지와 사용자 매크로를 실행하지 않습니다.

### 설정

TeXwing은 macOS의 언어 설정에 따라 한국어, 영어, 일본어, 중국어 간체·번체로 표시됩니다. 앱 언어만 바꾸려면 **시스템 설정 → 일반 → 언어 및 지역 → 응용 프로그램**에서 TeXwing을 추가하고 언어를 선택한 뒤 앱을 다시 여세요. 언어를 바꿔도 LaTeX 명령어와 변환 결과는 같습니다.

**영문자를 수학체로 변환**은 기본으로 켜져 있습니다. 켜면 입력한 영문 변수 `f(x)`가 `𝑓(𝑥)`로 바뀌고 끄면 `f(x)`로 유지됩니다. 수식 창과 단축어에 공통으로 적용되며 선택은 앱을 닫아도 유지됩니다.

**연산자 자동 띄어쓰기**는 기본으로 켜져 있습니다. 같은 입력 `\lnot(A \lor B)`가 켜면 `¬(𝐴 ∨ 𝐵)`, 끄면 `¬(𝐴∨𝐵)`로 변환됩니다. 끈 상태에서도 `\lor B`처럼 명령어와 뒤따르는 영문자를 공백으로 구분하세요. `\text{}` 안의 공백이나 `\hspace{2}`로 지정한 간격은 유지됩니다. 수식 창, Spotlight, 단축어에 공통으로 적용되며 앱을 다시 열어도 설정이 유지됩니다.

**설정…**에서 현재 단축키를 클릭한 뒤 원하는 조합을 누릅니다. ⌘, ⌥, ⌃ 중 하나 이상과 다른 키를 조합하거나 F1–F20을 쓸 수 있습니다. Esc는 입력을 취소하고 **단축키 초기화**는 ⌥Space를 다시 지정합니다. 등록할 수 없는 조합은 기존 단축키를 바꾸지 않습니다. 한글과 영문 키보드에서 같은 물리 키로 동작합니다.

처음 실행할 때 기본 조합을 사용할 수 없으면 가능한 대체 조합을 선택합니다. 이미 저장된 조합을 사용할 수 없으면 메뉴 막대 아이콘을 우클릭해 직접 바꿔 주세요. 단축키 등록에는 입력 모니터링 권한이 필요하지 않습니다.

| 키 | 기능 |
|---|---|
| `\` 또는 `₩` | 기호와 명령어 후보 보기 |
| ↑ ↓ | 후보 선택 |
| Tab 또는 클릭 | 커서에 있는 명령어 완성 |
| Tab | 분수 등의 다음 인수나 닫는 괄호 뒤로 이동 |
| ⌘, | 설정 열기 |
| Return | 결과를 일반 텍스트로 복사하고 닫기 |
| ⌘Return | 복사한 결과를 직전 앱에 붙여넣기 시도 |
| Esc | 창 숨기기 |
| ⌘Q | 앱 종료 |

자동 붙여넣기만 **시스템 설정 → 개인정보 보호 및 보안 → 손쉬운 사용** 권한이 필요합니다. 권한이 없거나 직전 앱을 찾을 수 없으면 클립보드에 복사한 상태에서 안내를 표시합니다. 직전 앱으로 포커스가 돌아오지 않았을 때는 직접 ⌘V를 누르세요. 비밀번호 입력창 등에서는 일반 붙여넣기를 사용하세요. 창을 다시 열면 직전 입력이 선택되어 바로 덮어쓸 수 있습니다.

## TeXwing IME 영문 입력기 (실험 기능)

**TeXwing**은 메뉴 막대 앱이고, **TeXwing IME**는 선택해서 설치하는 영문 입력기입니다. 앱 설정의 **TeXwing IME (실험 기능)** 아래에는 현재 선택한 입력기와 관계없이 macOS 입력 소스 목록에 등록됐는지가 표시됩니다.

1. **입력 소스에 추가 안 됨** 상태에서 **입력기 설정**을 누르면 TeXwing이 입력기를 설치하고 macOS에 추가를 요청합니다. 설정 창을 여는 것만으로는 설치되지 않습니다.
2. macOS가 **TeXwing**에 **TeXwing IME**를 활성화할 권한을 요청하면 **허용**을 누르세요. 등록이 확인되면 **입력 소스에 추가됨**으로 바뀝니다.
3. 메뉴 막대의 입력 메뉴에서 **𝑓 TeXwing IME**를 선택하세요. ABC와 두벌식은 그대로 유지됩니다.

이미 추가됐거나 상태를 확인할 수 없으면 **입력기 설정** 버튼이 [시스템 설정 → 키보드 → 텍스트 입력 → 편집](https://support.apple.com/ko-kr/guide/mac-help/-mchl84525d76/mac)을 엽니다.

**이전 테스트판 사용자**는 ABC 등 다른 입력기로 전환한 뒤 입력 소스 목록에서 기존 TeXwing IME를 제거하세요. 새 앱의 **입력기 설정**에서 다시 추가하면 설치된 입력기가 교체됩니다. 이전 버전이 계속 실행되면 로그아웃 후 다시 로그인하세요.

일반 영문은 그대로 입력합니다. 수식 창 안에서는 입력기가 중복 변환하지 않습니다.

- `\`를 누르면 입력 커서가 있는 화면에 명령어 후보가 최대 5개 표시됩니다. 커서 아래에 공간이 부족하면 위쪽에 표시하고, 앱에서 유효한 커서 좌표를 제공하지 않으면 후보 창은 숨깁니다. ↑·↓로 이동하고 Tab 또는 Return으로 선택합니다. `\in`을 입력한 뒤 `fty`를 더 입력하면 미리보기가 ∈에서 ∞로 바뀝니다. 기호만 입력할 때는 Space로도 확정할 수 있습니다.
- `$x^2` 뒤에서 Return 또는 키패드 Enter를 누르면 `$x^2$`와 같이 `𝑥²`가 입력됩니다. 수식 안에서 명령어를 일부만 입력했거나 화살표로 후보를 골랐다면 Return은 먼저 그 명령을 완성합니다. 수식을 계속 쓰려면 Tab으로 완성하세요.
- `\frac` 같은 명령을 선택하면 첫 번째 여는 중괄호까지 들어갑니다. `1}{2}`를 이어서 입력해 분수를 완성할 수 있습니다.
- 경고가 있어도 변환할 수 있는 부분은 확정합니다. 오류가 있는 수식을 확정하거나 Esc를 누르면 원문을 남깁니다. 입력기에는 별도의 오류 창이나 맞춤법 밑줄이 없습니다. `$200`처럼 금액으로 보이는 입력은 Return을 눌러도 유지됩니다.
- 한 번에 조합할 수 있는 길이는 UTF-16 512단위입니다.

수식 창과 같은 Rust 엔진을 사용하며, 수학체와 연산자 간격 설정을 읽습니다. 한글은 기존 macOS 입력기에서 입력합니다. Caps Lock 동작은 macOS의 입력 소스 설정을 따르며 TeXwing IME가 키를 가로채지 않습니다. TeXwing 메뉴 막대 앱을 종료해도 입력기는 독립적으로 동작합니다.

### 입력기 제거

**입력기 설정**에서 **TeXwing IME**를 선택하고 **−**를 누르세요. 유일한 영문 입력기가 TeXwing IME라면 먼저 ABC 등 다른 영문 입력기를 추가하세요.

앱 본체를 휴지통에 넣어도 별도로 설치된 입력기와 입력 소스 등록은 자동으로 제거되지 않습니다. 완전히 삭제하려면 먼저 입력 소스에서 **TeXwing IME**를 제거한 뒤, Finder의 **이동 → 폴더로 이동**에서 `~/Library/Input Methods/`를 열고 **TeXwingInput.app**만 휴지통으로 옮기세요. 사용 중이라는 메시지가 뜨면 로그아웃 후 다시 로그인해 삭제하세요.

## 수식 입력

- 수학체를 켜면 `f(x)`와 `$f(x)$` 모두 `𝑓(𝑥)`입니다. 문장 안의 수식만 바꾸려면 `함수 $f(x)$`처럼 씁니다.
- `\fr` 입력 → Tab → `a` → Tab → `b` → Tab을 누르면 `\frac{a}{b}`를 완성하고 그 뒤에서 계속 쓸 수 있습니다.
- `\in` 다음에 영문자가 오면 공백으로 구분하세요. 예를 들어 `x \in A`는 자동 띄어쓰기를 켜면 `𝑥 ∈ 𝐴`, 끄면 `𝑥∈𝐴`입니다.
- 로고 명령은 `\LaTeX` 또는 `\LaTeX{}`입니다. TeXwing은 `\Latex`와 `\latex`도 인식합니다. 입력창 왼쪽에는 조판된 벡터 로고를 사용하고, 미리보기와 클립보드에는 일반 텍스트 `𝐿ᴬ𝑇ᴇ𝑋`를 사용합니다.
- 유니코드에 없는 서식, 일부 위아래첨자와 복잡한 배열·다단 분수에는 한계가 있습니다. 미리보기에서 결과를 확인하세요. 미지원 입력 일부는 원문 그대로 남습니다. 한 번에 8,192 UTF-16 단위, 중괄호 깊이 48, 간격 명령당 128칸까지 처리합니다.

## Spotlight와 단축어

서명된 앱을 한 번 실행한 뒤 Spotlight에서 **TeXwing 수식 미리보기** 동작을 검색하세요. 동작의 LaTeX 수식 필드에 `f(x) \in`을 입력하면 `𝑓(𝑥) ∈`, `𝑓(𝑥)∫`, `𝑓(𝑥)∞` 같은 후보를 제공합니다. 선택한 결과는 클립보드에 복사됩니다. 후보가 나타나는 시점과 순서는 macOS에 따라 다릅니다.

같은 동작을 단축어에서도 사용할 수 있습니다. **TeXwing 수식 창 열기**, **LaTeX를 유니코드로 변환해 복사**, **수학 기호 찾기**도 지원합니다.

## 개발용 빌드

수식 창, Spotlight 미리보기, 영문 입력기는 `Native/`의 Rust 엔진을 공유합니다. 수식 변환과 자동완성 검색은 Mac에서 실행하며, 앱에 두 가지 글자 스타일의 사전과 명령어 899개를 내장합니다. 설치한 앱을 실행할 때는 Rust와 Node.js가 필요하지 않습니다.

소스에서 빌드하려면 전체 Xcode와 [Rust 및 Cargo](https://rustup.rs/)가 필요합니다. Apple Silicon에서 Rust 1.80.1로 테스트했습니다. Intel을 포함하는 유니버설 빌드는 `rustup target add x86_64-apple-darwin`으로 해당 표준 라이브러리도 준비하세요.

Apple Silicon Mac에서 `TeXwing.xcodeproj`를 열고 Debug 대상의 Signing & Capabilities에서 개발 팀을 선택한 뒤 실행합니다. Swift Package Manager가 Sparkle 2.11.0을 가져옵니다. Xcode와 명령줄 빌드는 모두 `Tools/build-native.sh`를 통해 `Native/Cargo.lock`에 고정한 의존성으로 Rust 정적 라이브러리를 빌드합니다.

```sh
bash build.sh
bash Tests/VerifyAppcast.sh
```

첫 명령은 다중 화면에서의 후보 창 위치, IMK 세션 전환과 지연 표시 취소, 입력 소스의 모의 전환 및 복구, 수식 변환, 자동 완성, 단축키, App Intents, 5개 언어의 번역과 언어별 변환 결과, 화면과 다크 모드 로고를 검사하고 `dist/Local/TeXwing.app`을 생성합니다. 테스트 중 실제 입력 소스 목록은 변경하지 않습니다. 이 임시 서명 앱은 자동 업데이트가 꺼져 있고 Spotlight나 단축어와 통신하지 못할 수 있습니다. Apple Development 인증서로 빌드하려면 `bash Sign-Spotlight.command`를 실행합니다. 두 번째 명령은 일회용 테스트 키로 앱 ZIP과 업데이트 피드의 서명을 검사합니다.

- 아이콘 원본을 수정했다면 `xcrun swift Tools/MakeIcon.swift XcodeResources/TeXwing.icns`로 다시 생성합니다.

### 엔진 검증

- `bash build.sh`는 수학체와 일반체의 변환 결과, 진단 유무, 명령어 899개와 후보 정렬 순서를 기존 엔진과 비교합니다. 원문 보존 등 의도적으로 바뀐 동작은 새 기대 결과와 진단 코드로 검사합니다. 세부 내용은 [호환성 검사](Tests/NativeParity/README.md)에 있습니다. 빈 인수를 받은 `\overset{}{}`, `\underset{}{}`, `\stackrel{}{}`는 잘못된 결과 문자열 `undefined`를 생략하고 인수 입력 안내를 표시합니다.
- Rust 단위 테스트는 `cargo test --locked --manifest-path Native/Cargo.toml`로 실행합니다. C 인터페이스와 입력 길이, 중첩 깊이, 잘못된 수식 처리도 검사합니다.
- MatTalX나 Sources/Adapter.js의 변환표를 수정하면 Node.js가 설치된 환경에서 `bash Tools/generate-native-data.sh`를 실행해 두 스타일의 사전과 기호 목록을 갱신합니다. `--check`를 붙이면 현재 파일과 비교합니다. 변환 함수의 동작이 바뀐 경우에는 Rust 파서도 수정합니다.
- [AppKit 메모리 측정 방법](Tests/Memory/README.md)과 [측정값](Tests/Memory/medians.csv)을 참고하세요. XcodeResources/Math.js는 이 비교에 쓰는 1.0.1 기준 파일입니다.

## 배포와 자동 업데이트

배포 앱은 Sparkle 2로 [최신 릴리스의 업데이트 피드](https://github.com/Bldg-7/TeXwing/releases/latest/download/appcast.xml)를 하루에 한 번 확인합니다. 설정에서 자동 업데이트를 끄거나 **지금 확인…**으로 직접 확인할 수 있습니다. 앱은 서명된 피드와 ZIP만 허용합니다.

배포용 Mac의 키체인에 Developer ID Application 인증서와 개인 키, 공증용 notarytool 프로필, `app.texwing.mac` 계정의 Sparkle 서명 키가 필요합니다. 첫 배포 때 만든 Sparkle 키는 이후 배포에도 유지하세요. 배포마다 Info.plist의 CFBundleVersion을 증가시킵니다.

```sh
export TEAM_ID="YOURTEAMID"
export GITHUB_REPOSITORY="Bldg-7/TeXwing"
bash Tools/release.sh --notarize "notary-profile"
```

스크립트는 공증과 검증을 완료한 후 결과 폴더의 `updates/`에 서명된 ZIP과 `appcast.xml`을 생성합니다. 두 파일을 이름과 내용 그대로 버전에 맞는 GitHub Release에 첨부하고 최신 정식 릴리스로 게시하세요. 기본 태그는 `v` 뒤에 CFBundleShortVersionString을 붙입니다.

## 출처

- [LaTeX Project 문자 로고 안내](https://www.latex-project.org/about/logos/) · [LaTeX.svg 원본](https://commons.wikimedia.org/wiki/File:LaTeX_logo.svg) · pdfLaTeX로 조판한 공개 벡터에 크기 조절용 viewBox를 추가했습니다.
- [MatTalX](https://github.com/samueleblanc/MatTalX) — © 2022 Samuel Leblanc, MIT. 원본 core.js, completion.js와 라이선스를 Vendor/MatTalX에 포함했습니다. MatTalX에서 추출한 사전을 Rust 엔진에 내장했습니다. JavaScriptCore는 기존 동작과 비교하는 테스트에서만 사용합니다.
- [Rust 엔진 의존성 라이선스](XcodeResources/Rust-LICENSES.txt)
- [Apple Spotlight 동작과 빠른 키](https://support.apple.com/ko-kr/guide/mac-help/mchl4953dfeb/mac) · [App Intents 개발 가이드](https://developer.apple.com/videos/play/wwdc2025/260/)
- [AppKit의 NSGlassEffectView](https://developer.apple.com/documentation/appkit/nsglasseffectview) · [Spotlight 화면 참고 이미지](https://www.apple.com/newsroom/images/2025/09/new-versions-of-apples-software-platforms-are-available-today/article/Apple-OS-availability-macOS-Tahoe-26-Spotlight_big.jpg.large_2x.jpg)
- [Sparkle](https://sparkle-project.org/) · [Sparkle 라이선스](XcodeResources/Sparkle-LICENSE.txt)
