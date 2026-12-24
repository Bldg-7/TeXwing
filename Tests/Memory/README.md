# TeXwing AppKit 메모리 측정

Apple Silicon Mac과 macOS 26 이상에서 프로젝트 루트의 다음 명령을 실행합니다. Rust 코드나 사전을 변경했다면 먼저 `bash build.sh`로 정적 라이브러리를 다시 빌드하세요.

```sh
bash build.sh
bash Tests/Memory/run.sh > .build/memory.csv
cat .build/memory.csv
```

측정용 실행 파일은 현재 앱의 Swift 소스와 Rust 정적 라이브러리를 사용합니다. 수학체와 연산자 자동 띄어쓰기를 켜고 경로별로 다섯 번씩 새 프로세스에서 측정합니다. 창을 화면에 띄우거나 시스템 Spotlight를 열지 않으며 앱 본체, 입력기, 시스템 보조 프로세스의 사용량은 포함하지 않습니다.

- `mixed`는 수식 10개를 한 글자씩 입력한 90개 상태를 Spotlight 검색 로직에 전달한 뒤 수식 창을 측정합니다. `hits`는 검색 후보 수의 합입니다.
- `direct`는 수식 창만 측정합니다. 생략된 Spotlight 열과 `hits`는 0입니다.
- 두 경로 모두 수식 창에 90단계 입력을 다섯 번 반복합니다. 각 입력에서 레이아웃을 갱신하고 완성된 수식의 변환 결과를 확인합니다.

메모리 열은 측정 프로세스의 `task_vm_info.phys_footprint` 값이며 단위는 바이트입니다. `base`는 AppKit 초기화 직후, `spotlight90`은 검색 90회 후, `palette90`과 `palette450`은 각각 수식 창 입력 90회와 450회 후에 100ms 기다린 값입니다. `_idle`은 직전 측정에서 1초 더 기다린 값입니다.

## Rust 전환 당시 기록

[samples.csv](samples.csv)와 [medians.csv](medians.csv)는 v1.0.1의 JavaScript 엔진과 전환 당시의 Rust 엔진을 같은 AppKit 코드로 비교한 기록입니다. 위 명령은 이 기록을 덮어쓰지 않습니다. 당시 측정에 사용한 파일의 해시와 비교 도구는 [v1.2 태그](https://github.com/Bldg-7/TeXwing/tree/v1.2/Tests/Memory)에서 확인할 수 있습니다.

기존 비교표에서 1MB는 10⁶바이트입니다. `difference_of_medians_MB`는 두 엔진의 중앙값 차이이고 `paired_difference_median_MB`는 같은 회차에서 측정한 차이의 중앙값입니다.
