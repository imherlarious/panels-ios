/* Panels web — the reader.
   Written in ES5 for iOS 9 Safari. A page is one JPEG the server has already
   sized for this screen (or cropped to one panel), so the iPad only has to draw
   it; guided view asks for each panel crop as it walks the page. */
(function () {
    'use strict';

    var book = null;
    var resizeTimer = null;
    var lastTap = 0;
    var gesture = null;

    var view = {
        page: 1,
        total: 1,
        guided: false,
        balloons: true,
        rtl: false,
        fitWidth: false,
        steps: null,
        step: 0,
        zoom: 1,
        panX: 0,
        panY: 0,
        chrome: true,
        image: 0,
        guides: 0,
        rendered: null
    };

    function el(id) {
        return document.getElementById(id);
    }

    function toggle(node, on) {
        if (!node) {
            return;
        }
        if (on) {
            node.classList.remove('hide');
        } else {
            node.classList.add('hide');
        }
    }

    function clamp(value, low, high) {
        return value < low ? low : (value > high ? high : value);
    }

    function note(text) {
        var node = el('note');
        node.textContent = text;
        toggle(node, true);
    }

    function request(url, method, body, done, fail) {
        var xhr = new XMLHttpRequest();
        xhr.open(method, url, true);
        if (body) {
            xhr.setRequestHeader('Content-Type', 'application/x-www-form-urlencoded');
        }
        xhr.onreadystatechange = function () {
            if (xhr.readyState !== 4) {
                return;
            }
            if (xhr.status >= 200 && xhr.status < 300) {
                if (done) {
                    done(xhr.responseText);
                }
            } else if (fail) {
                fail(xhr.responseText || ('The server answered ' + xhr.status));
            }
        };
        xhr.send(body || null);
    }

    function param(name) {
        var pairs = window.location.search.replace(/^\?/, '').split('&');
        for (var i = 0; i < pairs.length; i++) {
            var mark = pairs[i].indexOf('=');
            if (mark < 0) {
                continue;
            }
            if (decodeURIComponent(pairs[i].substring(0, mark)) === name) {
                return decodeURIComponent(pairs[i].substring(mark + 1).replace(/\+/g, ' '));
            }
        }
        return '';
    }

    /* ---- pages ---------------------------------------------------------- */

    function target() {
        var dpr = Math.min(2, window.devicePixelRatio || 1);
        return {
            w: Math.max(240, Math.round(window.innerWidth * dpr)),
            h: Math.max(240, Math.round(window.innerHeight * dpr))
        };
    }

    function pageUrl() {
        var size = target();
        var url = '/img/page/' + book.id + '?p=' + view.page + '&w=' + size.w + '&h=' + size.h;
        if (view.guided && view.steps && view.steps.length) {
            var step = view.steps[view.step];
            if (!step) {
                return url;
            }
            return url + '&box=' + step.l + ',' + step.t + ',' + step.r + ',' + step.b2;
        }
        if (view.fitWidth) {
            return url + '&fit=width';
        }
        return url;
    }

    function show() {
        var url = pageUrl();
        var img = el('page');
        var token = ++view.image;
        img.onload = function () {
            if (token !== view.image) {
                return;
            }
            layout();
            toggle(el('note'), false);
        };
        img.onerror = function () {
            if (token !== view.image) {
                return;
            }
            request(url, 'GET', null, function (text) {
                note(text);
            }, function (text) {
                note(text);
            });
        };
        img.src = url;
        layout();
        label();
        preload();
    }

    function layout() {
        var img = el('page');
        if (!img.naturalWidth) {
            return;
        }
        var vw = window.innerWidth;
        var vh = window.innerHeight;
        var tall = view.fitWidth && !view.guided;
        var scale = tall
            ? vw / img.naturalWidth
            : Math.min(vw / img.naturalWidth, vh / img.naturalHeight);
        var w = Math.round(img.naturalWidth * scale);
        var h = Math.round(img.naturalHeight * scale);
        img.style.width = w + 'px';
        img.style.height = h + 'px';
        img.style.left = Math.round((vw - w) / 2) + 'px';
        img.style.top = Math.round(tall ? 0 : (vh - h) / 2) + 'px';
        view.rendered = {w: w, h: h};
        clampPan();
        applyTransform();
    }

    function panBounds() {
        var vw = window.innerWidth;
        var vh = window.innerHeight;
        var size = view.rendered || {w: vw, h: vh};
        return {
            x: Math.max(0, (size.w * view.zoom - vw) / 2),
            y: Math.max(0, (size.h * view.zoom - vh) / 2)
        };
    }

    function clampPan() {
        var bounds = panBounds();
        view.panX = clamp(view.panX, -bounds.x, bounds.x);
        view.panY = clamp(view.panY, -bounds.y, bounds.y);
    }

    function applyTransform() {
        el('frame').style.webkitTransform = 'translate3d(' + Math.round(view.panX) + 'px,'
            + Math.round(view.panY) + 'px,0) scale(' + view.zoom + ')';
    }

    function label() {
        var text = 'Page ' + view.page + (view.total > 1 ? ' of ' + view.total : '');
        if (view.guided && view.steps && view.steps[view.step]) {
            var step = view.steps[view.step];
            var panels = 1;
            for (var i = 0; i < view.steps.length; i++) {
                panels = Math.max(panels, view.steps[i].p + 1);
            }
            text = view.page + ' / ' + view.total + ' \u00b7 panel '
                + (step.p + 1) + '/' + panels;
            if (step.b) {
                text += ' \u00b7 balloon ' + step.n;
            }
        }
        el('label').textContent = text;
        el('slider').value = view.page;
        toggle(el('next'), !!book.next);
    }

    function preload() {
        if (view.guided || view.page >= view.total) {
            return;
        }
        var size = target();
        var next = new Image();
        next.src = '/img/page/' + book.id + '?p=' + (view.page + 1)
            + '&w=' + size.w + '&h=' + size.h;
    }

    function save() {
        request('/api/progress/' + book.id, 'POST',
            'p=' + view.page + '&total=' + view.total, null, null);
    }

    /* ---- turning -------------------------------------------------------- */

    function go(page, wanted) {
        view.page = clamp(page, 1, view.total);
        view.zoom = 1;
        view.panX = 0;
        view.panY = 0;
        view.step = 0;
        el('slider').value = view.page;
        applyTransform();
        if (view.guided) {
            loadGuides(wanted, null);
        } else {
            view.steps = null;
            show();
        }
        save();
    }

    function advance() {
        if (view.guided && view.steps && view.step + 1 < view.steps.length) {
            view.step++;
            show();
            return;
        }
        if (view.page < view.total) {
            go(view.page + 1, 0);
            return;
        }
        if (book.next) {
            nextIssue();
            return;
        }
        note('That was the last page.');
    }

    function retreat() {
        if (view.guided && view.steps && view.step > 0) {
            view.step--;
            show();
            return;
        }
        if (view.page > 1) {
            go(view.page - 1, 'last');
            return;
        }
        note('This is the first page.');
    }

    function nextIssue() {
        if (!book || !book.next) {
            return;
        }
        window.location.href = '/reader?id=' + encodeURIComponent(book.next.id);
    }

    /* ---- guided view ---------------------------------------------------- */

    function firstBalloon() {
        if (!view.steps) {
            return 0;
        }
        for (var i = 0; i < view.steps.length; i++) {
            if (view.steps[i].b) {
                return i;
            }
        }
        return 0;
    }

    function loadGuides(wanted, keepPanel) {
        var token = ++view.guides;
        var url = '/api/guides/' + book.id + '?p=' + view.page
            + '&balloons=' + (view.balloons ? 1 : 0)
            + '&rtl=' + (view.rtl ? 1 : 0);
        request(url, 'GET', null, function (text) {
            if (token !== view.guides) {
                return;
            }
            var data = JSON.parse(text);
            view.steps = data.steps && data.steps.length ? data.steps : null;
            if (!view.steps) {
                view.guided = false;
                paintOptions();
                show();
                return;
            }
            var index = 0;
            if (typeof wanted === 'number') {
                index = wanted;
            } else if (wanted === 'last') {
                index = view.steps.length - 1;
            } else if (wanted === 'first-balloon') {
                index = firstBalloon();
            }
            if (typeof keepPanel === 'number') {
                for (var i = 0; i < view.steps.length; i++) {
                    if (view.steps[i].p === keepPanel) {
                        index = i;
                        break;
                    }
                }
            }
            view.step = clamp(index, 0, view.steps.length - 1);
            show();
        }, function (text) {
            if (token !== view.guides) {
                return;
            }
            note(text);
            view.guided = false;
            paintOptions();
            show();
        });
    }

    function paintOptions() {
        el('opt-panels').className = 'option' + (view.guided ? ' on' : ' off');
        el('opt-balloons').className = 'option' + (view.balloons ? ' on' : ' off');
        el('opt-rtl').className = 'option' + (view.rtl ? ' on' : ' off');
        el('opt-fit').className = 'option' + (view.fitWidth ? ' on' : ' off');
        el('opt-fit').textContent = view.fitWidth ? 'Fit: width' : 'Fit: whole page';
    }

    function setGuided(on) {
        view.guided = on;
        paintOptions();
        if (on) {
            if (!view.steps) {
                loadGuides(0, null);
            } else {
                show();
            }
        } else {
            view.steps = null;
            view.step = 0;
            show();
        }
    }

    function reloadGuides() {
        var frame = 0;
        if (view.steps && view.steps[view.step]) {
            frame = view.steps[view.step].p;
        }
        loadGuides(0, frame);
    }

    /* ---- gestures ------------------------------------------------------- */

    function spread(touches) {
        var dx = touches[0].clientX - touches[1].clientX;
        var dy = touches[0].clientY - touches[1].clientY;
        return Math.sqrt(dx * dx + dy * dy);
    }

    function onTouchStart(event) {
        if (event.touches.length >= 2) {
            gesture = {
                pinch: true,
                distance: Math.max(1, spread(event.touches)),
                zoom: view.zoom,
                moved: true
            };
            event.preventDefault();
            return;
        }
        var touch = event.touches[0];
        gesture = {
            pinch: false,
            x: touch.clientX,
            y: touch.clientY,
            when: Date.now(),
            moved: false,
            panX: view.panX,
            panY: view.panY
        };
    }

    function onTouchMove(event) {
        if (!gesture) {
            return;
        }
        if (gesture.pinch && event.touches.length >= 2) {
            var now = spread(event.touches);
            view.zoom = clamp(gesture.zoom * (now / gesture.distance), 1, 5);
            clampPan();
            applyTransform();
            event.preventDefault();
            return;
        }
        if (gesture.pinch || event.touches.length !== 1) {
            return;
        }
        var touch = event.touches[0];
        var dx = touch.clientX - gesture.x;
        var dy = touch.clientY - gesture.y;
        if (Math.abs(dx) > 8 || Math.abs(dy) > 8) {
            gesture.moved = true;
        }
        var bounds = panBounds();
        var zoomed = view.zoom > 1.01;
        var tall = !view.guided && view.fitWidth;
        if (zoomed || (tall && Math.abs(dy) > Math.abs(dx))) {
            view.panX = clamp(gesture.panX + dx, -bounds.x, bounds.x);
            view.panY = clamp(gesture.panY + dy, -bounds.y, bounds.y);
            applyTransform();
            event.preventDefault();
        }
    }

    function onTouchEnd(event) {
        if (!gesture) {
            return;
        }
        var finished = gesture;
        gesture = null;
        var touch = event.changedTouches ? event.changedTouches[0] : null;
        if (finished.pinch) {
            if (view.zoom < 1.05) {
                view.zoom = 1;
                view.panX = 0;
                view.panY = 0;
                applyTransform();
            }
            return;
        }
        if (!touch) {
            return;
        }
        var dx = touch.clientX - finished.x;
        var dy = touch.clientY - finished.y;
        var elapsed = Date.now() - finished.when;
        if (!finished.moved && elapsed < 500 && Math.abs(dx) < 12 && Math.abs(dy) < 12) {
            tap(touch.clientX);
            return;
        }
        if (view.zoom > 1.01) {
            return;
        }
        if (Math.abs(dx) > 50 && Math.abs(dx) > Math.abs(dy)) {
            if (dx < 0) {
                advance();
            } else {
                retreat();
            }
        }
    }

    function tap(x) {
        var width = window.innerWidth;
        var middle = x > width * 0.3 && x < width * 0.7;
        var now = Date.now();
        if (middle && now - lastTap < 320) {
            lastTap = 0;
            setGuided(!view.guided);
            return;
        }
        if (middle) {
            lastTap = now;
            window.setTimeout(function () {
                if (lastTap === now) {
                    lastTap = 0;
                    toggleChrome();
                }
            }, 320);
            return;
        }
        lastTap = 0;
        var forward = x > width / 2;
        if (view.rtl) {
            forward = !forward;
        }
        if (forward) {
            advance();
        } else {
            retreat();
        }
    }

    function toggleChrome() {
        view.chrome = !view.chrome;
        toggle(el('top'), view.chrome);
        toggle(el('bottom'), view.chrome);
        toggle(el('sheet'), false);
    }

    /* ---- wiring --------------------------------------------------------- */

    function start() {
        var id = param('id');
        if (!id) {
            window.location.href = '/';
            return;
        }
        request('/api/comic/' + id, 'GET', null, function (text) {
            book = JSON.parse(text);
            book.id = id;
            document.title = book.title;
            el('title').textContent = book.title;
            if (book.pdf) {
                window.location.href = '/pdf/' + id;
                return;
            }
            view.total = book.pages > 0 ? book.pages : 1;
            el('slider').max = view.total;
            if (book.next) {
                el('opt-next').textContent = 'Next: ' + book.next.name;
                toggle(el('opt-next'), true);
            }
            // ?panels=1 opens straight into guided view, so a panel-by-panel read
            // can be bookmarked or opened from the shelf without a double tap.
            view.guided = param('panels') === '1';
            // A server that renders each page itself can also cut a panel out of
            // it. One that serves the page as it is stored cannot, and says so, so
            // the menu does not offer a view that would never change the page.
            if (book.guides === false) {
                view.guided = false;
                toggle(el('opt-panels'), false);
                toggle(el('opt-balloons'), false);
            }
            paintOptions();
            toggle(el('top'), true);
            toggle(el('bottom'), true);
            view.chrome = true;
            go(book.page > 0 ? book.page : 1, 0);
            window.setTimeout(function () {
                if (view.chrome) {
                    toggleChrome();
                }
            }, 2600);
        }, function (text) {
            note(text);
        });

        var frame = el('frame');
        frame.addEventListener('touchstart', onTouchStart, false);
        frame.addEventListener('touchmove', onTouchMove, false);
        frame.addEventListener('touchend', onTouchEnd, false);
        frame.addEventListener('touchcancel', function () {
            gesture = null;
        }, false);

        el('back').onclick = function () {
            window.location.href = '/';
        };
        el('options').onclick = function () {
            var sheet = el('sheet');
            toggle(sheet, sheet.classList.contains('hide'));
        };
        el('opt-close').onclick = function () {
            toggle(el('sheet'), false);
        };
        el('opt-panels').onclick = function () {
            setGuided(!view.guided);
        };
        el('opt-balloons').onclick = function () {
            view.balloons = !view.balloons;
            paintOptions();
            if (view.guided) {
                reloadGuides();
            }
        };
        el('opt-rtl').onclick = function () {
            view.rtl = !view.rtl;
            paintOptions();
            if (view.guided) {
                reloadGuides();
            }
        };
        el('opt-fit').onclick = function () {
            view.fitWidth = !view.fitWidth;
            view.zoom = 1;
            view.panX = 0;
            view.panY = 0;
            paintOptions();
            if (!view.guided) {
                show();
            }
        };
        el('opt-goto').onclick = function () {
            var answer = window.prompt('Go to page\u2026', String(view.page));
            if (answer) {
                var page = parseInt(answer, 10);
                if (page > 0 && page <= view.total) {
                    go(page, 0);
                }
            }
            toggle(el('sheet'), false);
        };
        el('opt-next').onclick = function () {
            nextIssue();
        };
        el('next').onclick = function () {
            nextIssue();
        };
        el('slider').onchange = function () {
            var page = parseInt(this.value, 10);
            if (page > 0) {
                go(page, 0);
            }
        };

        window.addEventListener('orientationchange', function () {
            window.clearTimeout(resizeTimer);
            resizeTimer = window.setTimeout(function () {
                if (book) {
                    show();
                }
            }, 260);
        }, false);
        window.addEventListener('resize', function () {
            window.clearTimeout(resizeTimer);
            resizeTimer = window.setTimeout(function () {
                if (book) {
                    layout();
                }
            }, 260);
        }, false);
        document.addEventListener('gesturestart', function (event) {
            event.preventDefault();
        }, false);
    }

    start();
}());
