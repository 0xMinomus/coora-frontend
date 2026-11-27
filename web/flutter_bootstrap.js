// Shim Intl.v8BreakIterator dipasang SEBELUM loader Flutter: loader
// memeriksa API ini saat mendeteksi browser, dan bila API asli yang
// terbaca Chrome mencatat peringatan "deprecated" (Best Practices).
(function () {
  // Pasang berdasarkan fitur, bukan user agent: hanya Chromium yang punya
  // Intl.v8BreakIterator bawaan. Cek UA lama melewatkan Chrome di Mac (dan
  // Lighthouse desktop yang memakai UA Mac), sehingga API usang terpakai.
  // Safari tidak punya API ini, jadi tidak tersentuh.
  if (
    typeof Intl !== 'undefined' &&
    Object.prototype.hasOwnProperty.call(Intl, 'v8BreakIterator') &&
    typeof Intl.Segmenter === 'function'
  ) {
    // Hapus slot asli dulu: Chrome menandai slot bawaan sebagai usang,
    // jadi menimpa nilainya saja tetap memicu peringatan.
    try {
      delete Intl.v8BreakIterator;
    } catch (e) {}
    Intl.v8BreakIterator = function V8BreakIteratorShim(locales, options) {
      var type = (options && options.type) || 'word';
      var gran =
        type === 'character'
          ? 'grapheme'
          : type === 'sentence'
          ? 'sentence'
          : 'word';
      var seg = new Intl.Segmenter(locales, { granularity: gran });
      var breaks = [0];
      var idx = 0;

      this.adoptText = function (text) {
        var s = String(text || '');
        var out = [0];
        if (type === 'line') {
          var re = /(?:\r\n|\r|\n)|[^\s\-\u200B]+[\-\u200B]*[ \t]*/g;
          var m;
          while ((m = re.exec(s)) !== null) {
            var end = m.index + m[0].length;
            if (end > out[out.length - 1]) out.push(end);
          }
          if (out[out.length - 1] !== s.length) out.push(s.length);
        } else {
          for (var part of seg.segment(s)) {
            var endIdx = part.index + part.segment.length;
            if (endIdx > out[out.length - 1]) out.push(endIdx);
          }
          if (out[out.length - 1] !== s.length) out.push(s.length);
        }
        breaks = out;
        idx = 0;
      };
      this.first = function () {
        idx = 0;
        return breaks[0];
      };
      this.next = function () {
        idx++;
        return idx < breaks.length ? breaks[idx] : -1;
      };
      this.current = function () {
        return idx < breaks.length ? breaks[idx] : -1;
      };
      this.breakType = function () {
        return 'none';
      };
    };
  }

})();

{{flutter_js}}
{{flutter_build_config}}

(function () {
  function removeShell() {
    var el = document.getElementById('coora-shell');
    if (!el) return;
    el.classList.add('is-leaving');
    setTimeout(function () {
      el.remove();
    }, 200);
  }

  window.addEventListener('flutter-first-frame', removeShell, { once: true });

  _flutter.loader.load({
    // Tanpa ini engine diambil dari CDN padahal file lokal sudah di-preload,
    // sehingga skwasm terunduh dua kali.
    config: { canvasKitBaseUrl: 'canvaskit/' },
    onEntrypointLoaded: async function (engineInitializer) {
      const appRunner = await engineInitializer.initializeEngine();
      // Beri browser giliran di antara inisialisasi engine dan frame pertama.
      await new Promise(function (resolve) {
        setTimeout(resolve, 0);
      });
      await appRunner.runApp();
    },
  });
})();
