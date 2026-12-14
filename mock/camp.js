function scene() {
  return `<div class="scene">${art("building-terminal", "forge")}${art("building-storage", "crate")}${art("lumber", "lumber")}${art("fire", "bonfire")}<div class="campTitle">灰松营地  <small>Lv.${S.level}</small></div></div>`;
}
function menu(items) {
  return grid(items.map(([i, t, h, fn]) => btn(t, fn, i, h, "tile")).join(""));
}
function alertCard() {
  const a = S.pets.find((x) => !x.inBall && !x.dead && x.hunger < 30);
  return a
    ? `<div class="alert">${art(a.art)}<div><strong>${html(a.name)}饿了</strong><small>北边食槽里没有合适的食物</small></div>${big("立即处理", petGo(a.id, "A04"))}</div>`
    : note("营地伙伴都吃饱了。", "heart");
}
function feed(i) {
  const q = [30, 12.5, 15][i];
  S.food[i]--;
  p.hunger = Math.min(100, p.hunger + q);
  p.trust = Math.min(100, p.trust + (i === 0 ? 3 : 1));
  if (p.hunger >= 30 && p.status === "饥饿待工") p.status = "正在" + p.duty;
  done("已投喂 " + ["肉丸", "伙伴饲料", "浆果"][i]);
}
function crew() {
  return S.pets.filter((a) => !a.inBall && !a.dead);
}
function workingPet(x) {
  return (
    !x.dead &&
    !x.inBall &&
    !x.status.includes("休息") &&
    /正在|搬运|前往|巡逻|采蜜|守点/.test(x.status)
  );
}
function rally() {
  const working = crew().filter(workingPet).length;
  return `<div class="stats">${[
    ["驻守", crew().filter((x) => !x.follow).length + "/" + 4 * S.level],
    ["工作", working],
    ["休息", crew().filter((x) => x.status.includes("休息")).length],
    ["待处理", crew().filter((x) => x.hunger < 30).length],
  ]
    .map(([k, n]) => `<span>${k}<b>${n}</b></span>`)
    .join("")}</div>`;
}
function changeMode(msg) {
  p.status = msg;
  done(msg);
}
function beginWork(a = p) {
  return () => {
    S.me = a.id;
    go(a.main === "护卫" ? "E01" : "B01");
  };
}
Object.assign(pages, {
  A01: () =>
    `<div class="homeGrid"><button type="button" class="dashboard" title="查看营地总览" ${attr("A06")}>${scene()}${rally()}</button><div class="dashMenu">${menu(
      [
        ["paw", "我的伙伴", "状态与成长", "A02"],
        [
          "workpost",
          "安排工作",
          "分工与范围",
          () => go("A02", { jobPick: true }),
        ],
        ["storage", "仓库物资", "收货与调度", "D01"],
        ["terminal", "基地建设", "建造与升级", "D05"],
        ["workshop", "生产计划", "库存与补给", "D03"],
        ["gear", "更多管理", "战备与营地", "A05"],
      ],
    )}</div></div>${alertCard()}`,
  A02: () => {
    const list = S.pets.filter(
      (a) =>
        !v.filter ||
        v.filter === "全部" ||
        (v.filter === "工作中"
          ? workingPet(a)
          : a.hunger < 30 || a.dead || a.hp < a.max * 0.5),
    );
    const start = v.start || 0;
    return (
      group(
        tabs(["全部", "工作中", "需要帮助"], v.filter || "全部", updateTab),
        btn(v.jobPick ? "选一只安排工作" : "营地总览", "A06", "terminal"),
      ) +
      grid(
        list
          .slice(start, start + 6)
          .map(
            (a) =>
              `<button class="petCard" ${attr(
                v.target
                  ? () => {
                      log("技能命中 " + a.name);
                      back();
                      toast("已选择 " + a.name);
                    }
                  : a.dead
                    ? petGo(a.id, "E05")
                    : a.inBall
                      ? petGo(a.id, "C02")
                      : v.jobPick
                        ? beginWork(a)
                        : petGo(a.id, "A03"),
              )}>${art(a.art)}<span><strong>${html(a.name)}　<small>${a.species} Lv.${a.level}</small></strong>${metric("生命", a.hp, a.max, "#db795c")}<small class="${a.hunger < 30 ? "red" : ""}">${a.status} · ${a.duty} / ${place(a)}</small></span></button>`,
          )
          .join("") || note("没有符合条件的伙伴"),
      ) +
      group(
        btn(
          "上一页",
          update(() => (v.start = start - 6)),
          "",
          "",
          "",
          !start ? "已到首页" : "",
        ),
        `<b>${1 + start / 6} / ${Math.ceil(list.length / 6) || 1}</b>`,
        btn(
          "下一页",
          update(() => (v.start = start + 6)),
          "",
          "",
          "",
          start + 6 >= list.length ? "没有更多" : "",
        ),
      )
    );
    function updateTab(val) {
      v.filter = val;
      v.start = 0;
      render();
    }
  },
  A03: () =>
    split(
      who(),
      grid(
        [
          [
            p.main === "护卫" ? "战斗指令" : "安排工作",
            beginWork(),
            "workpost",
          ],
          [
            "跟随我",
            () => {
              p.follow = true;
              changeMode("随主人探索");
            },
            "paw",
          ],
          [
            p.status === "原地待命" ? "恢复原安排" : "原地待命",
            () =>
              changeMode(
                p.status === "原地待命" ? "正在" + p.duty : "原地待命",
              ),
            "lock",
          ],
          ["回家休息", () => changeMode("回家休息"), "bed"],
          ["喂食", "A04", "ration"],
          ["更换装备", "C05", "gear"],
          ["查看位置", "E04", "search"],
          ["查看详情", "C03", "book"],
          ["收回球内", "C06", "sphere"],
          ["打开背包", "C07", "cargo"],
          ["互动", "E06", "heart"],
          ["临时任务", "B07", "chop"],
          ["基地与随行", "J03", "terminal"],
          ["恢复原安排", () => changeMode("正在" + p.duty), "arrow"],
        ]
          .map((a) => btn(...a))
          .join(""),
      ),
    ),
  A04: () =>
    split(
      who(),
      pane(
        "给" + html(p.name) + "吃什么？",
        ["肉丸", "伙伴饲料", "浆果"]
          .map((name, i) =>
            row(
              name + " ×" + S.food[i],
              () => feed(i),
              ["喜欢 · 饱食 +30，信赖 +3", "饱食 +12.5", "饱食 +15"][i],
              ["ration", "toolkit", "plant"][i],
              false,
              !S.food[i]
                ? "背包里没有了"
                : p.hunger >= 100
                  ? "已经吃饱了"
                  : i === 0 &&
                      ["bunnyman", "beefalo", "grassgekko", "bee"].includes(
                        p.art,
                      )
                    ? "不适合草食伙伴"
                    : "",
            ),
          )
          .join(""),
      ) +
        group(
          btn("查看食槽", () => go("H01", { container: "食槽" })),
          btn("饲料生产", "H03"),
        ),
    ),
  A05: () =>
    menu([
      ["workpost", "工作区域", "木牌与运输", "B06"],
      ["work_gear", "高级分工", "固定设施与替补", "B08"],
      ["bed", "生活保障", "排班与轮休", "I04"],
      ["search", "伙伴定位", "寻找伙伴", "E04"],
      ["heart", "伙伴复活", "费用与领回", "E05"],
      ["guard", "营地战备", "护送与消耗", "E02"],
      ["book", "成员权限", "授权与档案", "I03"],
      ["cargo", "七天账本", "收入与支出", "F03"],
      ["star", "基地周报", "经营与改进", "F01"],
      ["egg", "发现图鉴", "组合与称号", "F04"],
    ]),
  A06: () =>
    split(
      scene() + (v.empty ? note("驻守 0/12 · 后勤 0/18") : rally()),
      pane(
        "今日营地",
        lines("今日作业 32 次 · 入库 74 件", "进食 8 份 · 耗材 14 件") +
          grid(
            btn("升级", "I01") +
              btn("打开球袋", "C02") +
              btn("加入基地", "J03") +
              btn("找不到伙伴", "E04") +
              btn("制度与轮休", "I04") +
              btn("成员档案", "I03"),
          ),
      ) +
        btn(
          "演示空营地",
          update(() => (v.empty = !v.empty)),
        ) +
        (v.empty ? note("暂无驻守伙伴。请在监工台附近放出一只伙伴。") : ""),
    ),
});
function dispatch(zone, role, dest, shared = false) {
  const area = S.zones[zone];
  if (zone >= 0 && !area?.bound)
    return go("J02", { reason: "木牌已失效，请重新选区。" });
  if (shared && !S.owner) return toast("只有主人可以改共用收货箱");
  if (shared) area.dest = dest;
  p.zone = zone;
  p.duty = role;
  p.follow = false;
  p.status =
    p.hunger < 30
      ? "饥饿待工"
      : p.status.includes("休息")
        ? "正在休息"
        : role === "伐木" && area?.protected
          ? "禁伐区待命"
          : "前往" + place(p);
  log("已安排" + role);
  go("B05");
}
const zoneName = (z) => html(z.name) + " #" + z.tag;
function zones(onSelect, all = false) {
  return S.zones
    .map((a, i) =>
      row(
        zoneName(a),
        () => onSelect(a, i),
        a.pos + " · 半径 " + a.radius + " 格" + (a.protected ? " · 禁伐" : ""),
        "workpost",
        all ? S.area === i : p.zone === i,
        !all && !a.bound ? "未绑定，请先管理木牌" : "",
      ),
    )
    .join("");
}
function seeZone(a, i) {
  S.area = i;
  go("B06");
}
function boxTitle(b) {
  return b ? html(b.name) + " #" + b.tag : "自动选择仓库";
}
function destination(zone) {
  return boxTitle(S.boxes[zone?.dest]);
}
function transport(zone) {
  const source = S.boxes[zone?.store];
  return source ? "交接 · " + boxTitle(source) : "采集伙伴自己送";
}
function areaCarrier() {
  return crew().find((a) => a.zone === S.area && a.duty === "搬运");
}
function pickCarrier() {
  if (!S.owner || !z.bound) return toast("请基地主人先绑定林场");
  const collector = stack.at(-1)?.id === "B03" ? S.me : null;
  const choices = crew().filter(
    (a) => a.id !== collector && (a.main === "搬运" || a.extra === "搬运"),
  );
  popup(
    "谁来搬？",
    note(zoneName(z) + " → " + destination(z) + "。基地箱旁不用立牌。") +
      (choices
        .map((a) => {
          const active = a.zone === S.area && a.duty === "搬运";
          return row(
            html(a.name),
            () => {
              function assign() {
                if (active) a.duty = "自动工作";
                else {
                  a.zone = S.area;
                  a.duty = "搬运";
                  a.follow = false;
                }
                a.status = active ? "自动分工" : "前往" + place(a);
                render();
                toast(a.name + (active ? "已解除搬运" : "将负责这条路线"));
              }
              if (active || a.zone >= 0 || a.duty !== "自动工作") {
                confirmDo(
                  active ? "解除搬运" : "确认调岗",
                  html(a.name) +
                    " · " +
                    a.duty +
                    " → " +
                    (active ? "自动工作" : zoneName(z) + "专职搬运"),
                  assign,
                );
              } else assign();
            },
            active ? "正在搬运，点此解除" : a.duty + " · " + place(a),
            a.art,
            active,
          );
        })
        .join("") || note("暂时没有其他搬运伙伴，可以先存货。")) +
      btn("暂不安排", () => dlg.close()),
  );
}
function handoff(index) {
  if (!S.owner || !z.bound) return toast("需要基地主人先绑定木牌");
  const source = S.boxes[index];
  const text = source
    ? "授权同区专职搬运伙伴取走「" +
      boxTitle(source) +
      "」超过保留量的可运物品。"
    : "采集伙伴直接送回基地。之前放入中转箱的物品留在原处。";
  confirmDo("调整全区运送方式", text, () => {
    z.store = index;
    if (source && !areaCarrier()) return pickCarrier();
    back();
    toast(transport(z));
  });
}
function changeDest(index) {
  const zone = S.area;
  if (!S.owner) return toast("只有基地主人可修改");
  if (z.dest === index && !v.manage) return dispatch(zone, v.role || p.duty);
  go("B04", { dest: index, role: v.role, manage: v.manage, old: z.dest });
}
function mapView(picker) {
  const x = v.x || 55,
    y = v.y || 48;
  return `<div class="map" id="map" ${
    picker
      ? attr((e) => {
          let b = e.target.closest(".map").getBoundingClientRect();
          v.x = Math.round(((e.clientX - b.left) * 100) / b.width);
          v.y = Math.round(((e.clientY - b.top) * 100) / b.height);
          render();
        })
      : ""
  }><div class="ring" style="left:${x}%;top:${y}%;width:${Math.min(85, (v.radius || z.radius) * 5)}%">+</div>${art("building-workpost")}${art("building-terminal")}</div>`;
}
const jobBtn = (role) =>
  row(
    role + (role === p.main ? " III" : " I"),
    () => go("B02", { role }),
    role === p.main ? "擅长 · 优先推荐" : "辅助工作",
    icons[role],
    p.duty === role,
  );
Object.assign(pages, {
  B01: () =>
    split(
      who() + btn("伙伴详情", "C03"),
      pane(
        "让" + html(p.name) + "做什么？",
        p.main === "护卫"
          ? btn("战斗指令", "E01")
          : jobBtn(p.main) +
              (p.extra ? jobBtn(p.extra) : "") +
              row(
                "自动工作",
                () => go("B02", { role: "自动工作" }),
                "只接擅长的任务",
                "terminal",
              ),
      ) +
        group(
          btn("继续上次工作", () => dispatch(p.zone, p.duty)),
          btn("只改工作范围", () => go("B02", { range: true })),
          btn("高级分工", "B08"),
        ),
    ),
  B02: () =>
    split(
      who() + note("已选 · " + (v.role || p.duty)),
      pane(
        "去哪里" + ((v.role || p.duty) === "伐木" ? "砍树" : "工作") + "？",
        row(
          "基地附近",
          () => dispatch(-1, v.role || p.duty),
          "半径 " + S.config[3] + " 格 · 自动入库",
          "terminal",
          p.zone < 0,
        ) +
          zones((a, i) => {
            S.area = i;
            if (v.range || (a.protected && (v.role || p.duty) === "伐木"))
              dispatch(i, v.role || p.duty);
            else go("B03", { role: v.role || p.duty });
          }),
      ) +
        group(
          btn("管理木牌", "B06"),
          btn("创建新工作区域", () => go("D05", { building: 3 })),
          btn("显示位置", "B11"),
        ),
    ),
  B03: () =>
    split(
      pane(
        zoneName(z),
        art("building-storage", "illustration") +
          note("同一块木牌共用收货箱") +
          big(
            "沿用并派工",
            () => (v.manage ? back() : dispatch(S.area, v.role || p.duty)),
            "cargo",
            destination(z),
          ),
      ),
      pane(
        "送回基地的哪个箱子？",
        row(
          "自动选择仓库",
          () => changeDest(-1),
          "遵守库存上限与过滤规则",
          "terminal",
        ) +
          S.boxes
            .map((b, i) =>
              b.field != null
                ? ""
                : row(
                    boxTitle(b),
                    () => changeDest(i),
                    b.pos + " · " + b.filter + " · 剩余 " + b.free + " 格",
                    "storage",
                    i === z.dest,
                    !b.free
                      ? "仓库已满"
                      : !["全部", "木材"].includes(b.filter) &&
                          (v.role || p.duty) === "伐木"
                        ? "不收木头"
                        : "",
                  ),
            )
            .join("") +
          row(
            "运送方式",
            "B10",
            transport(z),
            "supply",
            false,
            !z.remote ? "营地内直接入库" : "",
          ),
      ) + group(btn("仓储与改名", "D01")),
    ),
  B04: () => {
    const dest = v.dest ?? 1;
    return pane(
      "更换收货箱 · " + zoneName(z),
      lines(
        destination(z) + " → " + destination({ dest }),
        "影响伙伴 · " +
          (S.pets
            .filter((x) => x.zone === S.area)
            .map((x) => html(x.name))
            .join("、") || "暂无"),
        "原箱已有货物保留。新任务按新目的地交货。",
      ) +
        group(
          btn("取消", back),
          big(
            "确认更换",
            () => {
              if (!S.owner) return toast("仅主人可以操作");
              if (v.old !== undefined && z.dest !== v.old) return go("J02");
              if (v.manage) {
                z.dest = dest;
                done("已改送，等待交货", "D08");
              } else dispatch(S.area, v.role || p.duty, dest, true);
            },
            "",
            "",
            "",
            !S.owner ? "只有主人可修改" : "",
          ),
        ),
    );
  },
  B05: () =>
    split(
      who(),
      pane(
        "已安排" + html(p.name) + p.duty,
        note(
          place(p) +
            " · " +
            transport(S.zones[p.zone]) +
            " → " +
            destination(S.zones[p.zone]),
          "workpost",
        ) +
          lines(
            "当前 " + p.status,
            p.status === "饥饿待工"
              ? "请先补充食物"
              : p.status === "正在休息"
                ? "天亮上工"
                : "任务已同步到伙伴卡片",
          ) +
          group(
            btn("查看位置", "E04"),
            btn("继续安排", () => go("A02", { jobPick: true })),
            big("完成", home),
          ),
      ) +
        group(
          btn("喂食", "A04"),
          btn("查看住所", "I02"),
          btn("调整目标", "D04"),
          btn("模拟箱子失效", "J02"),
        ),
    ),
  B06: () =>
    split(
      pane(
        "营地木牌",
        zones(seeZone, true) +
          btn("新建木牌", () => go("D05", { building: 3 })),
      ),
      pane(
        zoneName(z),
        group(
          btn("改名", () => go("D02", { type: "zone" })),
          btn("预览", "B11"),
          btn(
            z.bound ? "解除绑定" : "绑定到营地",
            () =>
              z.bound
                ? go("B11")
                : update(() => (z.bound = true), "绑定成功")(),
            "",
            "",
            "",
            !S.owner ? "由营地主人操作" : "",
          ),
        ) +
          (z.bound
            ? `<h3>工作半径 · 地皮格</h3>` +
              tabs(
                [5, 8, 12, 18].map((i) => i + " 格"),
                [5, 8, 12, 18].indexOf(z.radius),
                (_, i) => {
                  z.radius = [5, 8, 12, 18][i];
                  render();
                },
              ) +
              group(
                btn(
                  z.protected ? "恢复伐木" : "设为禁伐区",
                  update(() => (z.protected = !z.protected)),
                ),
                btn("选择伙伴", "B09"),
                btn("工作分配", () => go("A02", { jobPick: true })),
              ) +
              row(
                "收货箱",
                () => go("B03", { manage: true }),
                destination(z),
                "storage",
              ) +
              row(
                "运送方式",
                "B10",
                transport(z),
                "supply",
                false,
                !z.remote ? "营地内直接入库" : "",
              ) +
              btn("仓储设置", "D01")
            : note("绑定后可设置范围、派人和送货。")),
      ),
    ),
  B07: () =>
    split(
      who() +
        group(
          btn("砍一棵树", () => changeMode("临时砍一棵树")),
          btn("把木材捡来", () => changeMode("临时拾取")),
          btn("恢复原安排", () => changeMode("正在" + p.duty)),
        ),
      pane(
        "点地图选中心 · 滚轮调范围",
        mapView(true) +
          pick(v, "task", ["指定林区", "指定拾取区"]) +
          tabs([2, 4, 6, 8], [2, 4, 6, 8].indexOf(v.radius || 4), (_, i) => {
            v.radius = 2 * i + 2;
            render();
          }) +
          group(
            btn("取消", back),
            big("确认选点", () =>
              changeMode(
                (v.task || "指定林区") + " · " + (v.radius || 4) + " 格",
              ),
            ),
          ),
      ),
    ),
  B08: () =>
    pane(
      "高级分工 · " + html(p.name),
      group(
        ...["自动", "专职", "优先"].map((k) =>
          btn(k, () => {
            p.duty = k === "自动" ? "自动工作" : p.main;
            changeMode(k + " · " + p.duty);
          }),
        ),
        btn("工作范围", () => go("B02", { range: true })),
        btn("排班与住所", "I02"),
        btn("木材目标", () => {
          S.job = 2;
          go("D04");
        }),
      ),
    ) +
    pane(
      "固定设施 · 选择人员",
      group(
        ...["西炉 #82", "东炉 #19", "冰箱 #67", "住所 #22"].map((a) =>
          btn(
            a,
            update(() => (S.facility = a)),
            "",
            "",
            S.facility === a ? "active" : "",
          ),
        ),
      ) +
        grid(
          row(
            S.facility || "西炉 #82",
            () => go("B09", { fixed: true }),
            S.fixed || "点击安排专职与替补",
            "smelt",
          ) +
            row(
              "调整编制",
              update(() => (S.cap = S.cap === 2 ? 1 : 2)),
              "编制 " + (S.cap || 1),
              "gear",
            ),
        ) +
        pick(S, "priority", ["低", "中", "高"]) +
        group(
          btn("批量安排", "I05"),
          btn("清空名单", () => go("I05", { batch: "清空本设施" })),
          btn("全员恢复自动", () => go("I05", { batch: "全员恢复自动" })),
          btn("定位", "E04"),
        ),
    ),
  B09: () =>
    pane(
      v.fixed ? S.facility || "西炉 #82" : zoneName(z),
      (v.fixed
        ? pick(v, "post", ["专职", "替补"])
        : note("选择伙伴调入，再点一次改回基地。工种保持不变。")) +
        grid(
          crew()
            .map((a) =>
              row(
                html(a.name),
                () => {
                  if (v.fixed)
                    S.fixed = S.fixed?.includes(a.name)
                      ? null
                      : a.name + " · " + (v.post || "专职");
                  else a.zone = a.zone === S.area ? -1 : S.area;
                  done("安排已更新");
                },
                v.fixed ? S.fixed || "选人" : a.duty + " · " + place(a),
                a.art,
                v.fixed ? S.fixed?.includes(a.name) : a.zone === S.area,
              ),
            )
            .join(""),
        ),
    ),
  B10: () => {
    const carrier = areaCarrier();
    return split(
      pane(
        zoneName(z),
        note("当前 · " + transport(z)) +
          lines(
            "基地收货 · " + destination(z),
            carrier
              ? "同区搬运 · " + html(carrier.name)
              : "暂无搬运伙伴，货先留在箱内",
          ) +
          group(
            btn("谁来搬", pickCarrier, "haul"),
            btn("模拟交货", "D08"),
            btn("仓库管理", "D01"),
          ),
      ),
      pane(
        "谁把货送回家？",
        row(
          "采集伙伴自己送",
          () => handoff(null),
          "无需在林场建箱",
          "paw",
          z.store == null,
        ) +
          S.boxes
            .map((b, i) =>
              b.field === S.area
                ? row(
                    "木箱交接 · " + boxTitle(b),
                    () => handoff(i),
                    b.pos + " · 木头 " + b.wood + " 根",
                    "storage",
                    z.store === i,
                  )
                : "",
            )
            .join("") +
          note(
            "林场木牌旁 3 格内放自己的木箱或龙鳞箱。基地箱旁不用立牌，点「谁来搬」直接选伙伴。",
          ),
      ),
    );
  },
  B11: () =>
    split(
      mapView(false),
      pane(
        zoneName(z),
        lines(
          z.pos,
          "半径 " + z.radius + " 格",
          z.protected ? "禁伐，其他工作照常" : "允许伐木",
        ) +
          note("解绑后，伙伴回到基地范围，个人工种不变。") +
          group(
            btn("取消", back),
            btn("确认解除", () =>
              confirmDo(
                "解除绑定",
                "将解除本区所有伙伴的范围和暂存安排。",
                () => {
                  z.bound = false;
                  z.store = null;
                  S.pets.forEach((x) => {
                    if (x.zone === S.area) x.zone = -1;
                  });
                  done("已解除绑定", "B06");
                },
              ),
            ),
          ),
      ),
    ),
});
