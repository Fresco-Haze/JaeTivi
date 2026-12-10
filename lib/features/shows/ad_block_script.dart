/// Hosts that only ever serve ads, trackers, or pop-unders.
const List<String> kBlockedHosts = [
  'doubleclick.net', 'googlesyndication.com', 'googleadservices.com',
  'popads.net', 'popcash.net', 'propellerads.com', 'propellerpops.com',
  'adsterra.com', 'onclickads.net', 'profitableratecpm.com', 'mgid.com',
  'revcontent.com', 'taboola.com', 'outbrain.com', 'hilltopads.net',
  'juicyads.com', 'a-ads.com', 'exoclick.com', 'clickadu.com',
  'adcash.com', 'bidvertiser.com', 'adnxs.com', 'pubmatic.com',
  'rubiconproject.com', 'casalemedia.com', '3lift.com', 'smartadserver.com',
  'yieldmo.com', 'cpmstar.com', 'trafficjunky.net', 'shorte.st', 'adf.ly',
];

/// True if [url] resolves to a known ad/tracker host.
bool isBlockedUrl(String url) {
  final host = Uri.tryParse(url)?.host ?? '';
  if (host.isEmpty) return false;
  return kBlockedHosts.any((b) => host == b || host.endsWith('.$b'));
}

/// Injected into embed pages: hides ad slots, floating widgets, push prompts,
/// pop-unders, and links that leave for ad hosts.
/// DOM-level only — neither webview package exposes request interception.
const String kAdBlockScript = r'''
(function () {
  if (window.__ab) return;
  window.__ab = true;

  const BLOCK = [
    'doubleclick.net','googlesyndication.com','googleadservices.com',
    'popads.net','popcash.net','propellerads.com','propellerpops.com',
    'adsterra.com','onclickads.net','profitableratecpm.com','mgid.com',
    'revcontent.com','taboola.com','outbrain.com','hilltopads.net',
    'juicyads.com','a-ads.com','exoclick.com','clickadu.com','adcash.com',
    'bidvertiser.com','adnxs.com','pubmatic.com','rubiconproject.com',
    'casalemedia.com','3lift.com','smartadserver.com','yieldmo.com',
    'cpmstar.com','trafficjunky.net','shorte.st','adf.ly'
  ];

  const SEL = [
    'iframe[src*="doubleclick"]','iframe[src*="googlesyndication"]',
    'iframe[src*="adservice"]','iframe[src*="popads"]','iframe[src*="popcash"]',
    'iframe[src*="propeller"]','iframe[src*="adsterra"]',
    'iframe[src*="highperformanceformat"]','iframe[src*="onclickads"]',
    'iframe[src*="profitableratecpm"]','iframe[src*="mgid"]',
    'iframe[style*="position: fixed"]','body > iframe[style]',
    'iframe[id^="container-"]','iframe[class^="container-"]',
    'iframe[style*="position: fixed"]',
    '[id^="ad-"]','[id*="-ad-"]','.adsbygoogle','[class*="adsbygoogle"]',
    '[class*="ad-overlay"]','[id*="ad-overlay"]','[class*="adbox"]',
    '[class*="banner-ad"]','[id*="banner-ad"]','[id*="ad_banner"]',
    '[class*="popunder"]','[id*="popunder"]',
    '[id*="onesignal"]','[class*="onesignal"]','[id*="pushwoosh"]',
    '[class*="pushwoosh"]','[class*="notix"]','[id*="notix"]',
    '[class*="pushhouse"]','[class*="gizmo"]','[class*="smartpush"]',
    '[class*="push-notification"]','[id*="push-notification"]',
    '[class*="gift"]','[id*="gift"]','[class*="bell"]','[id*="bell"]',
    '[class*="cookie-banner"]','[id*="cookie-banner"]'
  ].join(',');

  const css = document.createElement('style');
  css.id = '__ab_css';
  css.textContent = SEL + '{display:none!important}';
  (document.head || document.documentElement).appendChild(css);

  const sweep = () => {
    try {
      document.querySelectorAll(SEL).forEach(e => {
        e.style.setProperty('display', 'none', 'important');
      });
    } catch (e) {}
  };

  // Walk light DOM and shadow roots alike
  const collect = (root, out) => {
    if (out.length > 4000) return;
    let nodes;
    try { nodes = root.querySelectorAll('*'); } catch (e) { return; }
    for (const el of nodes) {
      out.push(el);
      if (el.shadowRoot) collect(el.shadowRoot, out);
    }
  };

  const PROMPT =
    /(new message|premium|subscribe|notification|allow|enable|turn on|proceed|vpn|learn more|read more|click here|sponsored|install|hide)/i;

  const hideFloating = () => {
    const nodes = [];
    collect(document.body, nodes);
    for (const el of nodes) {
      if (el.dataset.abHidden) continue;
      try {
        const cs = getComputedStyle(el);
        const r = el.getBoundingClientRect();
        if (r.width < 20 || r.height < 20) continue;

        const edge =
          r.bottom > innerHeight - 200 ||
          r.top < 320 ||
          r.right > innerWidth - 200 ||
          r.left < 60;

        // Frames expose no text, so judge purely by shape and position.
        // A player frame is roughly 16:9; a widget frame is not.
        if (el.tagName === 'IFRAME') {
          const style = el.getAttribute('style') || '';
          // Widget frames are fixed-position and carry inline style; players carry none
          if (style.includes('fixed') || style.includes('2147483647')) {
            if (r.width <= 900 && r.height <= 500) {
              el.style.setProperty('display', 'none', 'important');
              el.dataset.abHidden = '1';
            }
            continue;
          }
          const ratio = r.width / Math.max(r.height, 1);
          const playerish = ratio > 1.4 && ratio < 2.05;
          if (playerish) continue;
          if (r.width > 700 || r.height > 400) continue;
          if (!edge) continue;
          el.style.setProperty('display', 'none', 'important');
          el.dataset.abHidden = '1';
          continue;
        }

        if (el.tagName === 'VIDEO') continue;
        if (el.querySelector('video')) continue;

        const text = (el.innerText || '').trim();

        // B: push / subscribe prompt — no z-index or edge requirement
        if (text.length > 0 && text.length < 300 && PROMPT.test(text)) {
          if (r.width <= 820 && r.height <= 480) {
            el.style.setProperty('display', 'none', 'important');
            el.dataset.abHidden = '1';
          }
          continue;
        }

        // A: icon-only widget — must be fixed, high z, pinned to an edge
        if (cs.position !== 'fixed' && cs.position !== 'sticky') continue;
        if (!(parseInt(cs.zIndex, 10) > 100)) continue;
        if (r.width > 260 || r.height > 200) continue;
        const hasIcon = !!el.querySelector('img, svg, canvas, i');
        if (!(hasIcon && text.length <= 12)) continue;
        if (!edge) continue;
        el.style.setProperty('display', 'none', 'important');
        el.dataset.abHidden = '1';
      } catch (e) {}
    }
  };

  let pending = false;
  const sweepAll = () => {
    if (pending) return;
    pending = true;
    setTimeout(() => { pending = false; sweep(); hideFloating(); }, 500);
  };

  sweep();
  hideFloating();

  try {
    new MutationObserver(sweepAll).observe(document.documentElement, {
      childList: true, subtree: true,
    });
  } catch (e) {}

  const isAd = h => BLOCK.some(b => h === b || h.endsWith('.' + b));

  // Pop-unders
  window.open = function () { return null; };

  // Links and JS navigations that leave for ad hosts
  document.addEventListener('click', function (ev) {
    const a = ev.target && ev.target.closest ? ev.target.closest('a[href]') : null;
    if (!a) return;
    let h = '';
    try { h = new URL(a.href).hostname; } catch (e) { return; }
    if (isAd(h)) { ev.preventDefault(); ev.stopPropagation(); }
  }, true);
})();
''';