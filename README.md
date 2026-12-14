# remind-md-widget

A lightweight native macOS desktop widget for viewing, checking, and editing Markdown (`.md`) notes directly on your desktop — with two-way macOS Calendar (`EventKit`) sync and automatic daily rollover for unchecked tasks.

macOS 바탕화면에 띄워두고 **마크다운(`.md`) 메모를 즉시 조회·체크·편집**할 수 있는 경량 네이티브 데스크톱 위젯입니다.  
Obsidian, iCloud, Tailscale/Syncthing 등 파일 기반 동기화 폴더와 함께 쓰기 좋으며, macOS 캘린더(`EventKit`) 양방향 연동과 미완료 할 일 자동 이월을 지원합니다.

---

## Features / 주요 기능

- **Desktop Widget & Always-on-Top Toggle / 바탕화면 위젯 & 항상 위 토글**: Menu bar app (`LSUIElement`) hidden from Dock and `Cmd+Tab`, pinned to desktop level by default with a pin toggle for floating above windows.
- **One-Click Checkboxes & Double-Click Live Edit / 원클릭 체크 & 더블 클릭 편집**: Click any checkbox or its label to toggle `- [ ]` ↔ `- [x]` and auto-save; double-click text (or click Edit) for an Obsidian Live Preview-style editor.
- **Auto-Date Heading & Daily Rollover / 오늘 날짜 자동 생성 & 미완료 자동 이월**: Automatically creates today's `### yyyy.MM.dd.` heading on edit and rolls over unchecked `- [ ]` items from previous dates (including midnight/wake detection).
- **Two-Way macOS Calendar Sync (`EventKit`) / macOS 캘린더 양방향 연동**:
  - **Calendar → Memo**: Imports upcoming events (next 14 days, excluding subscription/birthday calendars) as `- [ ] Title - 18일 10시`.
  - **Memo → Calendar**: Writes `- [ ] Title - 18일` or `- [ ] Title - 18일 10시` back to your default macOS Calendar on edit completion.
- **In-Widget File Switcher / 위젯 내 파일 연결 UI**: Click the widget title to switch `.md` files, create a new `.md` note, or jump between recent files.
- **Standard Shortcuts / 표준 편집 단축키**: Supports `Cmd+X / C / V / A / Z / Shift+Z` and smart `- [ ] ` continuation on `Return`.

---

## Requirements / 요구 사항

- **macOS 14.0 (Sonoma)** or later
- Xcode or Xcode Command Line Tools (`xcode-select --install`)

---

## Installation & Build / 설치 및 실행

```bash
git clone https://github.com/nmtto/remind-md-widget.git
cd remind-md-widget
chmod +x build.sh
./build.sh
open /Applications/remind-md-widget.app
```

### First Run / 첫 실행 후 설정
1. On first launch, a default note (`~/Desktop/MemoWidget.md`) is created automatically. / 처음 실행하면 기본 메모 파일(`~/Desktop/MemoWidget.md`)이 자동으로 열립니다.
2. Click the widget title (or menu bar icon → **메모 파일 선택...**) to link your own Obsidian/Markdown `.md` file. / 위젯 상단 제목(또는 메뉴바 → **메모 파일 선택...**)을 눌러 기존 `.md` 파일을 연결할 수 있습니다.
3. Grant **Files/Folders** and **Calendar** permissions when prompted by macOS. / macOS의 **파일/폴더** 및 **캘린더 접근** 권한 팝업에서 **허용**을 눌러주세요.
4. Enable **로그인 시 자동 실행** from the menu bar to launch automatically on login.

---

## Author / 제작자

- **늠또 nmtto** — [nmtto.com](https://nmtto.com) / [sphir.com](https://sphir.com)

---

## License / 라이선스

[MIT License](LICENSE)
