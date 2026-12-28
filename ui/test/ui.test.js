import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { flushPromises, mount } from "@vue/test-utils";
import { nextTick } from "vue";
import App from "../src/App.vue";

const commands = [];
let wrapper;
let dnsStatus;

beforeEach(() => {
  commands.length = 0;
  dnsStatus = { enabled: false, state: "off", reason: "none", ipv6: "off" };
  localStorage.clear();
  document.documentElement.removeAttribute("data-theme");
  localStorage.setItem("netbird.language", "zh");
  window.ksu = {
    exec(command, _options, callbackName) {
      commands.push(command);
      let stdout = "";
      if (command.endsWith("webui status")) {
        stdout = JSON.stringify({
          daemonStatus: "running",
          netbirdIp: "100.64.0.2",
          management: { url: "https://api.netbird.io:443", connected: true },
          signal: { connected: true },
          peers: [{
            fqdn: "relay.example", netbirdIp: "100.64.0.3", status: "Connected",
            connectionType: "P2P", latency: "10 ms", transferReceived: 1024,
            transferSent: 2048, lastHandshake: "1 min ago"
          }, {
            fqdn: "offline.example", netbirdIp: "100.64.0.4", status: "Disconnected",
            connectionType: "Relayed", latency: "42 ms", transferReceived: 4096,
            transferSent: 8192, lastHandshake: "5 min ago"
          }]
        });
      } else if (command.endsWith("webui networks")) {
        stdout = "- ID: network-a\n  Network: 10.10.0.0/24\n  Status: Not selected";
      } else if (command.includes("webui health")) {
        stdout = JSON.stringify({ ok: true });
      } else if (command.endsWith("webui dns-status")) {
        stdout = JSON.stringify(dnsStatus);
      } else if (command.endsWith("webui version")) {
        stdout = "NetBird 0.80.0";
      }
      window[callbackName](0, stdout, "");
    }
  };
});

afterEach(() => {
  wrapper?.unmount();
  wrapper = undefined;
  document.body.querySelectorAll(".dialog-overlay").forEach((element) => element.remove());
  delete window.ksu_download;
  delete navigator.clipboard;
  vi.restoreAllMocks();
});

async function mountApp() {
  wrapper = mount(App, { attachTo: document.body });
  await flushPromises();
  return wrapper;
}

async function openTab(id) {
  await wrapper.get(`[data-tab="${id}"]`).trigger("click");
  await nextTick();
  await new Promise((resolve) => window.requestAnimationFrame(resolve));
  // tab data loads after the ~240ms slide transition (switch first, load after)
  await new Promise((resolve) => window.setTimeout(resolve, 260));
  await flushPromises();
}

function findButton(label, root = wrapper) {
  return root.findAll("button").find((button) => button.text().includes(label));
}

describe("mobile WebUI", () => {
  it("offers one DNS switch and explains encrypted DNS limitations", async () => {
    await mountApp();
    const settings = wrapper.get('[data-testid="dns-settings"]');
    expect(settings.text()).toContain("将本机明文 DNS 交给 NetBird 解析。");
    await settings.get('[role="switch"]').trigger("click");
    await flushPromises();
    expect(commands.some((command) => command.endsWith("webui dns-set 'on'"))).toBe(true);
  });
  it("shows DNS coverage and the cases it cannot redirect", async () => {
    dnsStatus = { enabled: true, state: "active", reason: "none", ipv6: "reject", resolver: "10.99.255.254:53", fallback: true, privateDns: "opportunistic", privateDnsActive: true, vpn: "tun0", health: "degraded", root: "intercept" };
    await mountApp();
    const settings = wrapper.get('[data-testid="dns-settings"]');
    expect(settings.get('[data-testid="dns-details"]').text()).toContain("原系统 DNS");
    expect(settings.text()).toContain("改走 IPv4 接管");
    expect(settings.text()).toContain("tun0");
    expect(settings.text()).toContain("交回原系统 DNS");
    expect(settings.text()).toContain("私人 DNS（自动）");
  });
  it("masks the management URL and toggles it with the small button", async () => {
    await mountApp();
    const row = wrapper.get('[data-testid="management-url-row"]');
    expect(row.text()).toContain("管理地址");
    expect(row.text()).toContain("***");
    expect(row.text()).not.toContain("api.netbird.io");
    const toggle = row.get('[data-testid="management-url-toggle"]');
    expect(toggle.attributes("aria-label")).toBe("查看管理地址");
    expect(toggle.attributes("aria-pressed")).toBe("false");
    await toggle.trigger("click");
    expect(row.text()).toContain("https://api.netbird.io:443");
    expect(row.text()).not.toContain("***");
    expect(toggle.attributes("aria-label")).toBe("隐藏管理地址");
    expect(toggle.attributes("aria-pressed")).toBe("true");
    await toggle.trigger("click");
    expect(row.text()).toContain("***");
  });

  it("opens the management URL externally in both hidden and visible states", async () => {
    const openExternal = vi.fn();
    window.ksu_download = { openExternal };
    await mountApp();
    const row = wrapper.get('[data-testid="management-url-row"]');
    await row.get('[data-testid="management-url-link"]').trigger("click");
    expect(openExternal).toHaveBeenCalledTimes(1);
    expect(openExternal).toHaveBeenLastCalledWith("https://api.netbird.io:443");
    await row.get('[data-testid="management-url-toggle"]').trigger("click");
    await row.get('[data-testid="management-url-link"]').trigger("click");
    expect(openExternal).toHaveBeenCalledTimes(2);
  });

  it("copies the management URL when external opening is unavailable", async () => {
    const writeText = vi.fn().mockResolvedValue(undefined);
    Object.defineProperty(navigator, "clipboard", { configurable: true, value: { writeText } });
    vi.spyOn(window, "open").mockReturnValue(null);
    await mountApp();
    const row = wrapper.get('[data-testid="management-url-row"]');
    await row.get('[data-testid="management-url-link"]').trigger("click");
    await flushPromises();
    expect(writeText).toHaveBeenCalledWith("https://api.netbird.io:443");
    expect(wrapper.text()).toContain("管理地址已复制");
  });

  it("renders the local NetBird wordmark and five mobile destinations", async () => {
    await mountApp();
    expect(wrapper.get(".brand-mark svg").attributes("viewBox")).toBe("0 0 40 23");
    expect(wrapper.text()).toContain("运行中");
    expect(wrapper.text()).toContain("100.64.0.2");
    expect(wrapper.findAll("[data-tab]")).toHaveLength(5);
    expect(wrapper.get('[data-tab="overview"]').attributes("aria-current")).toBe("page");
  });

  it("keeps the app shell height stable when the WebView resizes for the keyboard", async () => {
    const originalHeight = window.innerHeight;
    const heightDescriptor = Object.getOwnPropertyDescriptor(window, "innerHeight");
    await mountApp();
    const baselineHeight = document.documentElement.style.getPropertyValue("--app-shell-height");
    expect(baselineHeight).toBe(`${originalHeight}px`);

    Object.defineProperty(window, "innerHeight", { configurable: true, value: originalHeight - 280 });
    window.dispatchEvent(new Event("resize"));
    expect(document.documentElement.style.getPropertyValue("--app-shell-height")).toBe(baselineHeight);
    expect(document.documentElement.style.getPropertyValue("--dialog-viewport-height")).toBe("");
    expect(document.documentElement.hasAttribute("data-keyboard-open")).toBe(false);

    if (heightDescriptor) Object.defineProperty(window, "innerHeight", heightDescriptor);
    else delete window.innerHeight;
    window.dispatchEvent(new Event("resize"));
  });

  it("switches destinations with navigation clicks and horizontal swipes", async () => {
    await mountApp();
    await wrapper.get('[data-tab="peers"]').trigger("click");
    await nextTick();
    expect(wrapper.get('[data-tab="peers"]').attributes("aria-current")).toBe("page");
    expect(wrapper.get(".status-banner").classes()).toContain("is-compact");
    expect(wrapper.get(".view-stage").exists()).toBe(true);

    const page = wrapper.find(".page-scroll");
    await page.trigger("touchstart", { touches: [{ clientX: 260, clientY: 220 }] });
    await page.trigger("touchend", { changedTouches: [{ clientX: 70, clientY: 224 }] });
    await nextTick();
    expect(wrapper.get('[data-tab="networks"]').attributes("aria-current")).toBe("page");

    await page.trigger("touchstart", { touches: [{ clientX: 70, clientY: 220 }] });
    await page.trigger("touchend", { changedTouches: [{ clientX: 260, clientY: 224 }] });
    await nextTick();
    expect(wrapper.get('[data-tab="peers"]').attributes("aria-current")).toBe("page");

    await wrapper.get('[data-tab="overview"]').trigger("click");
    await nextTick();
    expect(wrapper.get(".status-banner").classes()).not.toContain("is-compact");
  });

  it("shows the selected destination before a slow bridge read completes", async () => {
    let pendingCallback;
    window.ksu.exec = (command, _options, callbackName) => {
      commands.push(command);
      pendingCallback = () => window[callbackName](0, "", "");
    };
    await mountApp();
    await wrapper.get('[data-tab="networks"]').trigger("click");
    await nextTick();
    expect(wrapper.get('[data-tab="networks"]').attributes("aria-current")).toBe("page");
    expect(wrapper.text()).toContain("Networks / Routes");
    expect(wrapper.text()).toContain("读取中");
    // the view switched instantly; the read fires after the slide transition
    await new Promise((resolve) => window.setTimeout(resolve, 260));
    await flushPromises();
    expect(commands.some((command) => command.endsWith("webui networks"))).toBe(true);
    pendingCallback?.();
  });

  it("shows the empty Peer state when the daemon has no peers", async () => {
    window.ksu.exec = (_command, _options, callbackName) => {
      window[callbackName](0, JSON.stringify({ daemonStatus: "running", peers: [] }), "");
    };
    await mountApp();
    await openTab("peers");
    expect(wrapper.text()).toContain("暂无对端");
  });

  it("shows bridge errors without hiding the service status panel", async () => {
    window.ksu.exec = (_command, _options, callbackName) => {
      window[callbackName](2, "", "bridge unavailable");
    };
    await mountApp();
    expect(wrapper.text()).toContain("检查失败");
    expect(wrapper.text()).toContain("bridge unavailable");
    expect(wrapper.find(".status-banner").exists()).toBe(true);
  });

  it("renders Peer connection type, handshake, latency, and transfer data", async () => {
    await mountApp();
    await openTab("peers");
    expect(wrapper.text()).toContain("P2P");
    expect(wrapper.text()).toContain("1 min ago");
    expect(wrapper.text()).toContain("10 ms");
    expect(wrapper.text()).toContain("1 KB");
    expect(wrapper.text()).toContain("2 KB");
    expect(wrapper.find(".peer-avatar").exists()).toBe(false);
    expect(wrapper.findAll(".peer-ident strong").map((node) => node.text())).toContain("relay.example");
  });

  it("filters Peers by connection state and sorts by latency", async () => {
    await mountApp();
    await openTab("peers");
    const names = () => [...wrapper.element.querySelectorAll(".peer-ident strong")].map((node) => node.textContent);
    expect(names()).toEqual(["offline.example", "relay.example"]);

    await wrapper.find(".peer-filter-trigger").trigger("click");
    await flushPromises();
    let menu = document.body.querySelector('[role="menu"]');
    [...menu.querySelectorAll('[role="menuitemradio"]')].find((item) => item.textContent.includes("仅已连接")).click();
    await flushPromises();
    expect(names()).toEqual(["relay.example"]);

    await wrapper.find(".peer-filter-trigger").trigger("click");
    await flushPromises();
    menu = document.body.querySelector('[role="menu"]');
    [...menu.querySelectorAll('[role="menuitemradio"]')].find((item) => item.textContent.includes("仅未连接")).click();
    await flushPromises();
    expect(names()).toEqual(["offline.example"]);

    await wrapper.find(".peer-filter-trigger").trigger("click");
    await flushPromises();
    menu = document.body.querySelector('[role="menu"]');
    [...menu.querySelectorAll('[role="menuitemradio"]')].find((item) => item.textContent.includes("全部 Peer")).click();
    await flushPromises();
    await wrapper.find(".peer-filter-trigger").trigger("click");
    await flushPromises();
    menu = document.body.querySelector('[role="menu"]');
    [...menu.querySelectorAll('[role="menuitemradio"]')].find((item) => item.textContent.includes("延迟由低到高")).click();
    await flushPromises();
    expect(names()).toEqual(["relay.example", "offline.example"]);

    await wrapper.find(".peer-filter-trigger").trigger("click");
    await flushPromises();
    menu = document.body.querySelector('[role="menu"]');
    [...menu.querySelectorAll('[role="menuitemradio"]')].find((item) => item.textContent.includes("流量由高到低")).click();
    await flushPromises();
    expect(names()).toEqual(["offline.example", "relay.example"]);
  });

  it("loads Networks and invokes the append action for one route", async () => {
    await mountApp();
    await openTab("networks");
    expect(wrapper.text()).toContain("network-a");
    expect(wrapper.text()).toContain("10.10.0.0/24");
    await findButton("全部启用").trigger("click");
    await flushPromises();
    expect(commands.some((command) => command.endsWith("webui networks-select 'all'"))).toBe(true);
    await wrapper.find(".network-action").trigger("click");
    await flushPromises();
    expect(commands.some((command) => command.endsWith("webui networks-append 'network-a'"))).toBe(true);
  });

  it("shows connection controls without daemon start/stop actions", async () => {
    await mountApp();
    expect(findButton("断开网络")).toBeTruthy();
    expect(findButton("重连网络")).toBeTruthy();
    expect(findButton("停止守护进程")).toBeUndefined();
    expect(findButton("启动守护进程")).toBeUndefined();
  });

  it("loads automation rules and renders the history destination", async () => {
    window.ksu.exec = (command, _options, callbackName) => {
      commands.push(command);
      const stdout = command.endsWith("automation-list")
        ? "auto-ab12cd34\tNight route\tdisconnect\t1\tall\tdaily:22:00"
        : command.endsWith("automation-log") ? "v=1 ts=2026-10-26T20:30:00+08:00 rule=auto-ab12cd34 action=disconnect event=success key=auto-ab12cd34:2026-10-26T20:30" : JSON.stringify({ daemonStatus: "Connected", peers: [] });
      window[callbackName](0, stdout, "");
    };
    await mountApp();
    await openTab("automation");
    expect(wrapper.text()).toContain("Night route");
    expect(wrapper.text()).toContain("执行记录");
    expect(commands.some((command) => command.endsWith("webui automation-list"))).toBe(true);
    expect(commands.some((command) => command.endsWith("webui automation-log"))).toBe(true);
  });

  it("renders peer event triggers and the notify action in automation rules", async () => {
    window.ksu.exec = (command, _options, callbackName) => {
      commands.push(command);
      const stdout = command.endsWith("automation-list")
        ? "auto-ab12cd34\tPeer relay alert\tnotify\t1\tall\tpeer-type:peer-a.example:Relayed\t0"
        : command.endsWith("automation-log") ? "" : JSON.stringify({ daemonStatus: "Connected", peers: [] });
      window[callbackName](0, stdout, "");
    };
    await mountApp();
    await openTab("automation");
    expect(wrapper.text()).toContain("Peer relay alert");
    expect(wrapper.text()).toContain("连接方式变为 peer-a.example → Relayed");
    expect(wrapper.text()).toContain("事件触发");
    expect(wrapper.text()).toContain("通知");
  });

  it("shows ten automation log entries at a time and loads the next batch", async () => {
    const logs = Array.from({ length: 12 }, (_, index) => {
      const minute = String(index).padStart(2, "0");
      return `v=1 ts=2026-10-26T20:${minute}:00+08:00 rule=auto-ab12cd34 action=disconnect event=success key=auto-ab12cd34:2026-10-26T20:${minute}`;
    }).join("\n");
    window.ksu.exec = (command, _options, callbackName) => {
      commands.push(command);
      const stdout = command.endsWith("automation-list")
        ? "auto-ab12cd34\tNight route\tdisconnect\t1\tall\tdaily:22:00"
        : command.endsWith("automation-log") ? logs : JSON.stringify({ daemonStatus: "Connected", peers: [] });
      window[callbackName](0, stdout, "");
    };
    await mountApp();
    await openTab("automation");
    await wrapper.findAll('[role="tab"]')[1].trigger("click");
    const history = wrapper.find(".automation-log-list");
    expect(history.findAll(".automation-log-row")).toHaveLength(10);
    expect(history.find("button.automation-log-more").text()).toBe("加载更多");
    await history.find("button.automation-log-more").trigger("click");
    expect(history.findAll(".automation-log-row")).toHaveLength(12);
    expect(history.find("button.automation-log-more").exists()).toBe(false);
  });

  it("opens the rule sheet without auto-focusing an input or raising the keyboard", async () => {
    await mountApp();
    await openTab("automation");
    await findButton("新建规则").trigger("click");
    await nextTick();
    await flushPromises();
    const input = document.body.querySelector(".automation-form input");
    expect(input).toBeTruthy();
    expect(document.activeElement).not.toBe(input);
    expect(document.activeElement?.tagName).not.toBe("INPUT");
  });

  it("creates automation rules enabled without exposing execution settings or a rule ID field", async () => {
    await mountApp();
    await openTab("automation");
    await findButton("新建规则").trigger("click");
    const nameInput = document.body.querySelector('.automation-form input[aria-label="规则名称"]');
    expect(nameInput).toBeTruthy();
    nameInput.value = "Office schedule";
    nameInput.dispatchEvent(new Event("input", { bubbles: true }));
    const form = document.body.querySelector('.automation-form');
    expect(form.textContent).not.toContain("执行设置");
    expect(form.querySelector('.automation-form-body')).toBeTruthy();
    const notificationSwitch = document.body.querySelector('.automation-form .ui-switch');
    expect(notificationSwitch).toBeTruthy();
    expect(notificationSwitch.getAttribute("aria-checked")).toBe("false");
    form.dispatchEvent(new Event("submit", { bubbles: true, cancelable: true }));
    await flushPromises();
    expect(commands.some((command) => command.endsWith("webui automation-save '' 'Office schedule' 'disconnect' '1' 'all' 'daily:22:00' '0'"))).toBe(true);
    expect(document.body.querySelector('.automation-form input[aria-label="规则 ID"]')).toBeNull();
    expect(document.body.querySelector('.automation-form input[aria-label="Priority"]')).toBeNull();
    expect(document.body.querySelector('.automation-form')).toBeNull();
  });

  it("saves repeated schedule conditions with the selected matching mode", async () => {
    await mountApp();
    await openTab("automation");
    await findButton("新建规则").trigger("click");
    const dialog = document.body.querySelector(".automation-sheet");
    const form = dialog.querySelector(".automation-form");
    const footer = dialog.querySelector(".automation-sheet-footer");
    const notificationSwitch = dialog.querySelector('.automation-form .ui-switch');
    notificationSwitch.click();
    await nextTick();
    expect(footer).toBeTruthy();
    expect(form.contains(footer)).toBe(false);
    const nameInput = dialog.querySelector('.automation-form input[aria-label="规则名称"]');
    nameInput.value = "Work hours";
    nameInput.dispatchEvent(new Event("input", { bubbles: true }));
    await nextTick();
    await dialog.querySelector(".automation-add-condition").click();
    await nextTick();
    const conditionRows = dialog.querySelectorAll(".automation-condition-row");
    conditionRows[1].querySelector("select").value = "weekly";
    conditionRows[1].querySelector("select").dispatchEvent(new Event("change", { bubbles: true }));
    await nextTick();
    const weekday = conditionRows[1].querySelector(".automation-weekday-select");
    weekday.value = "5";
    weekday.dispatchEvent(new Event("change", { bubbles: true }));
    conditionRows[1].querySelector('input[aria-label="执行时间"]').value = "06:30";
    conditionRows[1].querySelector('input[aria-label="执行时间"]').dispatchEvent(new Event("input", { bubbles: true }));
    const modeButtons = [...dialog.querySelectorAll(".automation-segmented button")];
    modeButtons.find((button) => button.textContent.includes("任一满足")).click();
    await nextTick();
    dialog.querySelector(".automation-form").dispatchEvent(new Event("submit", { bubbles: true, cancelable: true }));
    await flushPromises();
    expect(commands.some((command) => command.endsWith("webui automation-save '' 'Work hours' 'disconnect' '1' 'any' 'daily:22:00' 'weekly:5@06:30' '1'"))).toBe(true);
  });

  it("saves peer event conditions and a notify action", async () => {
    await mountApp();
    await openTab("automation");
    await findButton("新建规则").trigger("click");
    const dialog = document.body.querySelector(".automation-sheet");
    const form = dialog.querySelector(".automation-form");
    const nameInput = dialog.querySelector('.automation-form input[aria-label="规则名称"]');
    nameInput.value = "Peer relay alert";
    nameInput.dispatchEvent(new Event("input", { bubbles: true }));
    await nextTick();
    [...dialog.querySelectorAll(".automation-action-segmented button")].find((button) => button.textContent.includes("通知")).click();
    await nextTick();
    expect(dialog.querySelector(".automation-notification-field")).toBeNull();
    const typeSelect = dialog.querySelector(".automation-condition-row select");
    typeSelect.value = "peer-type";
    typeSelect.dispatchEvent(new Event("change", { bubbles: true }));
    await nextTick();
    const peerInput = dialog.querySelector('.automation-form input[aria-label="Peer 域名"]');
    expect(peerInput).toBeTruthy();
    peerInput.value = "peer-a.example";
    peerInput.dispatchEvent(new Event("input", { bubbles: true }));
    const connectionSelect = dialog.querySelector(".automation-peer-type-select");
    connectionSelect.value = "Relayed";
    connectionSelect.dispatchEvent(new Event("change", { bubbles: true }));
    await nextTick();
    expect(dialog.querySelector(".automation-preview").textContent).toContain("peer-a.example");
    form.dispatchEvent(new Event("submit", { bubbles: true, cancelable: true }));
    await flushPromises();
    expect(commands.some((command) => command.endsWith("webui automation-save '' 'Peer relay alert' 'notify' '1' 'all' 'peer-type:peer-a.example:Relayed' '0'"))).toBe(true);
  });


  it("renders screen state conditions from automation rules", async () => {
    window.ksu.exec = (command, _options, callbackName) => {
      commands.push(command);
      const stdout = command.endsWith("automation-list")
        ? "auto-ab12cd34\tScreen guard\tnotify\t1\tall\tscreen-off,screen-on:30,range:22:00-07:00\t0"
        : command.endsWith("automation-log") ? "" : JSON.stringify({ daemonStatus: "Connected", peers: [] });
      window[callbackName](0, stdout, "");
    };
    await mountApp();
    await openTab("automation");
    expect(wrapper.text()).toContain("Screen guard");
    expect(wrapper.text()).toContain("熄屏 · 亮屏 30秒 · 时间范围 22:00–07:00");
    expect(wrapper.text()).toContain("事件触发");
  });

  it("renders battery and power source conditions from automation rules", async () => {
    window.ksu.exec = (command, _options, callbackName) => {
      commands.push(command);
      const stdout = command.endsWith("automation-list")
        ? "auto-ab12cd34\tBattery guard\tnotify\t1\tall\tbattery<=20,power:charging\t0"
        : command.endsWith("automation-log") ? "" : JSON.stringify({ daemonStatus: "Connected", peers: [] });
      window[callbackName](0, stdout, "");
    };
    await mountApp();
    await openTab("automation");
    expect(wrapper.text()).toContain("Battery guard");
    expect(wrapper.text()).toContain("电量阈值 ≤ 20% · 供电状态 充电中/外接电源");
    expect(wrapper.text()).toContain("事件触发");
  });

  it("saves a time range condition that can cross midnight", async () => {
    await mountApp();
    await openTab("automation");
    await findButton("新建规则").trigger("click");
    const dialog = document.body.querySelector(".automation-sheet");
    const form = dialog.querySelector(".automation-form");
    const nameInput = dialog.querySelector('.automation-form input[aria-label="规则名称"]');
    nameInput.value = "Late night range";
    nameInput.dispatchEvent(new Event("input", { bubbles: true }));
    await nextTick();
    const typeSelect = dialog.querySelector(".automation-condition-row select");
    typeSelect.value = "range";
    typeSelect.dispatchEvent(new Event("change", { bubbles: true }));
    await nextTick();
    expect(dialog.querySelector(".automation-condition-hint").textContent).toContain("跨午夜");
    const startInput = dialog.querySelector('.automation-form input[aria-label="开始时间"]');
    const endInput = dialog.querySelector('.automation-form input[aria-label="结束时间"]');
    expect(endInput.value).toBe("07:00");
    startInput.value = "23:00";
    startInput.dispatchEvent(new Event("input", { bubbles: true }));
    endInput.value = "06:30";
    endInput.dispatchEvent(new Event("input", { bubbles: true }));
    await nextTick();
    expect(dialog.querySelector(".automation-preview").textContent).toContain("时间范围 23:00–06:30");
    form.dispatchEvent(new Event("submit", { bubbles: true, cancelable: true }));
    await flushPromises();
    expect(commands.some((command) => command.endsWith("webui automation-save '' 'Late night range' 'disconnect' '1' 'all' 'range:23:00-06:30' '0'"))).toBe(true);
  });

  it("saves pure screen state and screen duration conditions", async () => {
    await mountApp();
    await openTab("automation");
    await findButton("新建规则").trigger("click");
    const dialog = document.body.querySelector(".automation-sheet");
    const form = dialog.querySelector(".automation-form");
    const nameInput = dialog.querySelector('.automation-form input[aria-label="规则名称"]');
    nameInput.value = "Screen rule";
    nameInput.dispatchEvent(new Event("input", { bubbles: true }));
    await nextTick();
    [...dialog.querySelectorAll(".automation-action-segmented button")].find((button) => button.textContent.includes("通知")).click();
    await nextTick();
    const firstSelect = dialog.querySelector(".automation-condition-row select");
    firstSelect.value = "screen-off";
    firstSelect.dispatchEvent(new Event("change", { bubbles: true }));
    await nextTick();
    expect(dialog.querySelector(".automation-screen-input")).toBeTruthy();
    await dialog.querySelector(".automation-add-condition").click();
    await nextTick();
    const rows = dialog.querySelectorAll(".automation-condition-row");
    const secondSelect = rows[1].querySelector("select");
    secondSelect.value = "screen-on";
    secondSelect.dispatchEvent(new Event("change", { bubbles: true }));
    await nextTick();
    const duration = rows[1].querySelector('.automation-form input[aria-label="持续秒数"]');
    duration.value = "30";
    duration.dispatchEvent(new Event("input", { bubbles: true }));
    await nextTick();
    expect(dialog.querySelector(".automation-preview").textContent).toContain("熄屏 · 亮屏 30秒");
    form.dispatchEvent(new Event("submit", { bubbles: true, cancelable: true }));
    await flushPromises();
    expect(commands.some((command) => command.endsWith("webui automation-save '' 'Screen rule' 'notify' '1' 'all' 'screen-off' 'screen-on:30' '0'"))).toBe(true);
  });

  it("saves battery and power source conditions", async () => {
    await mountApp();
    await openTab("automation");
    await findButton("新建规则").trigger("click");
    const dialog = document.body.querySelector(".automation-sheet");
    const form = dialog.querySelector(".automation-form");
    const nameInput = dialog.querySelector('.automation-form input[aria-label="规则名称"]');
    nameInput.value = "Battery rule";
    nameInput.dispatchEvent(new Event("input", { bubbles: true }));
    await nextTick();
    const firstSelect = dialog.querySelector(".automation-condition-row select");
    firstSelect.value = "battery";
    firstSelect.dispatchEvent(new Event("change", { bubbles: true }));
    await nextTick();
    expect(dialog.querySelector(".automation-battery-fields")).toBeTruthy();
    const batteryInput = dialog.querySelector('.automation-form input[aria-label="电量百分比"]');
    expect(batteryInput.value).toBe("20");
    batteryInput.value = "15";
    batteryInput.dispatchEvent(new Event("input", { bubbles: true }));
    await dialog.querySelector(".automation-add-condition").click();
    await nextTick();
    const rows = dialog.querySelectorAll(".automation-condition-row");
    const secondSelect = rows[1].querySelector("select");
    secondSelect.value = "power";
    secondSelect.dispatchEvent(new Event("change", { bubbles: true }));
    await nextTick();
    expect(rows[1].querySelector(".automation-power-select")).toBeTruthy();
    expect(dialog.querySelector(".automation-preview").textContent).toContain("电量阈值 ≤ 15% · 供电状态 充电中/外接电源");
    form.dispatchEvent(new Event("submit", { bubbles: true, cancelable: true }));
    await flushPromises();
    expect(commands.some((command) => command.endsWith("webui automation-save '' 'Battery rule' 'disconnect' '1' 'all' 'battery<=15' 'power:charging' '0'"))).toBe(true);
  });

  it("shows a persistent progress toast while a confirmed action is pending", async () => {
    let completeRefresh;
    window.ksu.exec = (command, _options, callbackName) => {
      commands.push(command);
      if (command.endsWith("netbird.service refresh")) {
        completeRefresh = () => window[callbackName](0, "", "");
      } else if (command.endsWith("webui status")) {
        window[callbackName](0, JSON.stringify({ daemonStatus: "running", peers: [] }), "");
      } else {
        window[callbackName](0, "", "");
      }
    };
    await mountApp();
    await findButton("刷新运行时规则").trigger("click");
    document.body.querySelector(".dialog-footer button:last-child").click();
    await flushPromises();

    expect(wrapper.find(".notice-toast").text()).toContain("操作中");
    expect(wrapper.find(".notice-spinner").exists()).toBe(true);
    expect(wrapper.find(".notice-spinner").classes()).toContain("spinner-motion");
    expect(findButton("刷新系统路由").element.disabled).toBe(true);

    completeRefresh();
    await flushPromises();
    expect(wrapper.find(".notice-toast").text()).toContain("操作已完成");
    expect(wrapper.find(".notice-spinner").exists()).toBe(false);
  });

  it("keeps destructive network deselection behind confirmation", async () => {
    await mountApp();
    await openTab("networks");
    await findButton("全部停用").trigger("click");
    await flushPromises();
    expect(document.body.querySelector('[role="alertdialog"]')).toBeTruthy();
    expect(commands.some((command) => command.includes("webui networks-deselect"))).toBe(false);
    document.body.querySelector(".dialog-footer button:last-child").click();
    await flushPromises();
    expect(commands.some((command) => command.endsWith("webui networks-deselect 'all'"))).toBe(true);
  });

  it("disconnects the network from the power card after confirmation", async () => {
    await mountApp();
    await findButton("断开网络").trigger("click");
    await flushPromises();
    expect(commands.some((command) => command.endsWith("webui down"))).toBe(false);
    const dialog = document.body.querySelector('[role="alertdialog"]');
    expect(dialog).toBeTruthy();
    expect(dialog.textContent).toContain("断开 NetBird 网络");
    dialog.querySelector(".dialog-footer button:last-child").click();
    await flushPromises();
    expect(document.body.querySelector('[role="alertdialog"]')).toBeNull();
    expect(wrapper.find(".notice-toast").text()).toContain("正在断开网络");
    expect(commands.some((command) => command.endsWith("webui down"))).toBe(false);
    await new Promise((resolve) => window.requestAnimationFrame(() => window.requestAnimationFrame(resolve)));
    await flushPromises();
    expect(commands.some((command) => command.endsWith("webui down"))).toBe(true);
  });

  it("keeps daemon controls out of the WebUI after disconnecting", async () => {
    window.ksu.exec = (command, _options, callbackName) => {
      commands.push(command);
      const stdout = command.endsWith("webui status")
        ? JSON.stringify({ daemonStatus: "Disconnected", peers: [] })
        : "";
      window[callbackName](0, stdout, "");
    };
    await mountApp();
    expect(wrapper.text()).toContain("未连接");
    expect(findButton("停止守护进程")).toBeUndefined();
    expect(findButton("启动守护进程")).toBeUndefined();
    expect(findButton("断开网络").element.disabled).toBe(true);
    expect(findButton("重连网络").element.disabled).toBe(false);

    await openTab("networks");
    expect(wrapper.text()).toContain("未连接网络");
    expect(wrapper.text()).not.toContain("全部启用");
    expect(commands.some((command) => command.endsWith("webui networks"))).toBe(false);
  });

  it("drops cached networks and shows a stopped placeholder after the daemon stops", async () => {
    let stopped = false;
    window.ksu.exec = (command, _options, callbackName) => {
      commands.push(command);
      if (command.endsWith("webui status")) {
        if (stopped) return window[callbackName](1, "{\"daemon\":\"stopped\"}", "");
        return window[callbackName](0, JSON.stringify({ daemonStatus: "Connected", peers: [] }), "");
      }
      if (command.endsWith("webui networks")) {
        return window[callbackName](0, "- ID: network-a\n  Network: 10.10.0.0/24\n  Status: Not selected", "");
      }
      window[callbackName](0, "", "");
    };
    await mountApp();
    await openTab("networks");
    expect(wrapper.text()).toContain("network-a");
    const networksReadsBeforeStop = commands.filter((command) => command.endsWith("webui networks")).length;

    stopped = true;
    await openTab("peers");
    // force a status reload (the tab-switch read respects the 5s cooldown)
    const page = wrapper.find(".page-scroll");
    await page.trigger("touchstart", { touches: [{ clientX: 150, clientY: 200 }] });
    await page.trigger("touchend", { changedTouches: [{ clientX: 150, clientY: 340 }] });
    await flushPromises();
    expect(wrapper.text()).toContain("已停止");
    await openTab("networks");
    expect(wrapper.text()).toContain("守护进程已停止");
    expect(wrapper.text()).not.toContain("network-a");
    expect(commands.filter((command) => command.endsWith("webui networks")).length).toBe(networksReadsBeforeStop);
  });

  it("keeps the newest diagnostic response when requests finish out of order", async () => {
    const pending = [];
    window.ksu.exec = (command, _options, callbackName) => {
      commands.push(command);
      if (command.endsWith("webui status")) {
        window[callbackName](0, JSON.stringify({ daemonStatus: "running", peers: [] }), "");
      } else if (command.endsWith("webui dns-status")) {
        window[callbackName](0, JSON.stringify({ enabled: false, state: "off" }), "");
      } else {
        pending.push({ command, complete: (stdout) => window[callbackName](0, stdout, "") });
      }
    };
    await mountApp();
    await openTab("diagnostics");
    await findButton("读取版本").trigger("click");
    await findButton("读取状态").trigger("click");
    expect(pending).toHaveLength(2);

    pending.find((request) => request.command.endsWith("webui state")).complete("newest state result");
    await flushPromises();
    pending.find((request) => request.command.endsWith("webui version")).complete("stale version result");
    await flushPromises();
    expect(wrapper.text()).toContain("newest state result");
    expect(wrapper.text()).not.toContain("stale version result");
  });

  it("shows a section error and a loading state while retrying", async () => {
    let networksAttempts = 0;
    let completeRetry;
    window.ksu.exec = (command, _options, callbackName) => {
      commands.push(command);
      if (command.endsWith("webui networks")) {
        networksAttempts += 1;
        if (networksAttempts === 1) {
          window[callbackName](2, "", "networks unavailable");
        } else {
          completeRetry = (errno, stdout, stderr) => window[callbackName](errno, stdout, stderr);
        }
      } else {
        window[callbackName](0, "", "");
      }
    };
    await mountApp();
    await openTab("networks");
    expect(wrapper.text()).toContain("networks unavailable");

    const networksSection = wrapper.findAll(".section-card").find((section) => section.text().includes("Networks / Routes"));
    await findButton("重试", networksSection).trigger("click");
    await nextTick();
    expect(wrapper.text()).toContain("读取中");
    completeRetry(0, "- ID: network-b\n  Network: 10.20.0.0/24\n  Status: Not selected", "");
    await flushPromises();
    expect(wrapper.text()).toContain("network-b");
  });

  it("checks health, reads diagnostics, and confirms Profile changes", async () => {
    await mountApp();
    await openTab("diagnostics");
    expect(wrapper.text()).toContain("健康检查");
    await findButton("检查").trigger("click");
    await flushPromises();
    expect(wrapper.text()).toContain("通过");

    await findButton("读取版本").trigger("click");
    await flushPromises();
    expect(wrapper.text()).toContain("NetBird 0.80.0");

    await wrapper.get("#profile-name").setValue("work-profile");
    await findButton("切换 Profile").trigger("click");
    await flushPromises();
    const dialog = document.body.querySelector('[role="alertdialog"]');
    expect(dialog).toBeTruthy();
    expect(dialog.getAttribute("aria-modal")).toBe("true");
    expect(document.getElementById(dialog.getAttribute("aria-labelledby"))).toBeTruthy();
    expect(document.getElementById(dialog.getAttribute("aria-describedby"))).toBeTruthy();
    expect(commands.some((command) => command.includes("webui profile-select"))).toBe(false);
    document.body.querySelector(".dialog-footer button:first-child").click();
    await flushPromises();
    expect(commands.some((command) => command.includes("webui profile-select"))).toBe(false);

    await findButton("切换 Profile").trigger("click");
    await flushPromises();
    document.body.querySelector(".dialog-footer button:last-child").click();
    await flushPromises();
    expect(commands.some((command) => command.endsWith("webui profile-select 'work-profile'"))).toBe(true);
  });

  it("closes confirmations with Escape without running the protected action", async () => {
    await mountApp();
    await findButton("刷新运行时规则").trigger("click");
    await flushPromises();
    const dialog = document.body.querySelector('[role="alertdialog"]');
    expect(dialog).toBeTruthy();
    dialog.dispatchEvent(new KeyboardEvent("keydown", { key: "Escape", bubbles: true, cancelable: true }));
    await flushPromises();
    expect(document.body.querySelector('[role="alertdialog"]')).toBeNull();
    expect(commands.some((command) => command.endsWith("netbird.service refresh"))).toBe(false);
  });

  it("requires confirmation before refreshing runtime rules", async () => {
    await mountApp();
    await findButton("刷新运行时规则").trigger("click");
    await flushPromises();
    expect(commands.some((command) => command.endsWith("netbird.service refresh"))).toBe(false);
    document.body.querySelector(".dialog-footer button:last-child").click();
    await flushPromises();
    expect(commands.some((command) => command.endsWith("netbird.service refresh"))).toBe(true);
  });

  it("offers four persisted theme presets and restores the saved selection", async () => {
    await mountApp();
    expect(document.documentElement.dataset.theme).toBe("amber");
    await wrapper.find(".theme-menu-trigger").trigger("click");
    await flushPromises();
    const menu = document.body.querySelector('[role="menu"]');
    expect(menu).toBeTruthy();
    expect(menu.textContent).toContain("NetBird 默认");
    expect(menu.textContent).toContain("绿色");
    expect(menu.textContent).toContain("蓝色");
    expect(menu.textContent).toContain("玫红色");
    const themeItems = [...menu.querySelectorAll('[role="menuitemradio"]')];
    expect(themeItems[0].textContent).toContain("NetBird 默认");
    const amber = themeItems.find((item) => item.textContent.includes("NetBird 默认"));
    amber.click();
    await flushPromises();
    expect(document.documentElement.dataset.theme).toBe("amber");
    expect(localStorage.getItem("netbird.theme")).toBe("amber");

    wrapper.unmount();
    wrapper = mount(App, { attachTo: document.body });
    await flushPromises();
    expect(document.documentElement.dataset.theme).toBe("amber");
  });

  it("selects language from its dropdown without changing the active view", async () => {
    await mountApp();
    await wrapper.find(".language-menu-trigger").trigger("click");
    await flushPromises();
    const menu = document.body.querySelector('[role="menu"]');
    const english = [...menu.querySelectorAll('[role="menuitemradio"]')].find((item) => item.textContent.includes("English"));
    expect(english).toBeTruthy();
    english.click();
    await nextTick();
    expect(wrapper.text()).toContain("Console");
    expect(wrapper.get('[data-tab="overview"]').attributes("aria-current")).toBe("page");
    expect(localStorage.getItem("netbird.language")).toBe("en");

    await wrapper.find(".theme-menu-trigger").trigger("click");
    await flushPromises();
    const themeMenu = document.body.querySelector('[role="menu"]');
    expect(themeMenu.textContent).toContain("Blue");
    expect(themeMenu.textContent).not.toContain("蓝色");
  });
});
