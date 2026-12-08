/* Panels web — the shelf.
   Plain ES5 on purpose: the iPad 2 runs iOS 9's Safari, which has no fetch,
   no arrow functions worth trusting and no object-fit. */
(function () {
    'use strict';

    var shelf = 0;
    var dir = '';
    var query = '';
    var data = null;
    var timer = null;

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

    function note(text) {
        var node = el('note');
        node.textContent = text;
        toggle(node, true);
    }

    function get(url, done) {
        var request = new XMLHttpRequest();
        request.open('GET', url, true);
        request.onreadystatechange = function () {
            if (request.readyState !== 4) {
                return;
            }
            if (request.status >= 200 && request.status < 300) {
                done(request.responseText);
            } else {
                note(request.responseText || ('The library could not be read (' + request.status + ')'));
            }
        };
        request.send();
    }

    function load() {
        var url = '/api/library?shelf=' + shelf
            + '&dir=' + encodeURIComponent(dir)
            + '&q=' + encodeURIComponent(query);
        get(url, function (text) {
            data = JSON.parse(text);
            dir = data.dir;
            render();
        });
    }

    function render() {
        el('crumb').textContent = data.crumb;
        toggle(el('up'), !!data.upRel);
        el('comics').className = 'shelf' + (shelf === 0 ? ' on' : '');
        el('books').className = 'shelf' + (shelf === 1 ? ' on' : '');
        renderRail();
        renderGrid();
    }

    function cover(id, width) {
        var box = document.createElement('div');
        box.className = 'cover';
        var img = document.createElement('img');
        img.alt = '';
        img.src = '/img/cover/' + id + '?w=' + width;
        img.onerror = function () {
            img.style.display = 'none';
            box.className = 'cover blank';
        };
        box.appendChild(img);
        return box;
    }

    function label(text) {
        var node = document.createElement('div');
        node.className = 'kind';
        node.textContent = text;
        return node;
    }

    function band(page, total) {
        var track = document.createElement('div');
        track.className = 'progress-band';
        var fill = document.createElement('i');
        fill.style.width = Math.max(3, Math.round(100 * page / total)) + '%';
        track.appendChild(fill);
        return track;
    }

    function renderRail() {
        var rail = el('rail');
        rail.innerHTML = '';
        var items = data.reading || [];
        toggle(rail, items.length > 0);
        if (!items.length) {
            return;
        }
        var heading = document.createElement('h2');
        heading.textContent = 'Continue reading';
        rail.appendChild(heading);
        for (var i = 0; i < items.length; i++) {
            var read = items[i];
            var card = document.createElement('a');
            card.className = 'card';
            card.href = '/reader?id=' + encodeURIComponent(read.id);
            card.appendChild(cover(read.id, 150));
            var name = document.createElement('div');
            name.className = 'name';
            name.textContent = read.title;
            card.appendChild(name);
            var meta = document.createElement('div');
            meta.className = 'meta';
            meta.textContent = read.total > 0
                ? 'Page ' + read.page + ' of ' + read.total
                : 'Page ' + read.page;
            card.appendChild(meta);
            if (read.total > 1) {
                card.appendChild(band(read.page, read.total));
            }
            rail.appendChild(card);
        }
    }

    function folderTile(folder) {
        var node = document.createElement('button');
        node.type = 'button';
        node.className = 'tile';
        var box = cover(folder.cover, 260);
        var count = document.createElement('div');
        count.className = 'count';
        count.textContent = folder.count === 1 ? '1 comic' : folder.count + ' comics';
        box.appendChild(count);
        node.appendChild(box);
        var name = document.createElement('div');
        name.className = 'name';
        name.textContent = folder.name;
        node.appendChild(name);
        var meta = document.createElement('div');
        meta.className = 'meta';
        meta.textContent = 'Folder';
        node.appendChild(meta);
        node.onclick = function () {
            dir = folder.rel;
            query = '';
            el('find').value = '';
            load();
        };
        return node;
    }

    function comicTile(comic) {
        var node = document.createElement('a');
        node.className = 'tile';
        if (comic.pdf) {
            node.href = '/pdf/' + comic.id;
            node.target = '_blank';
        } else {
            node.href = '/reader?id=' + encodeURIComponent(comic.id);
        }
        if (comic.pdf) {
            var box = document.createElement('div');
            box.className = 'cover blank';
            box.appendChild(label('PDF'));
            node.appendChild(box);
        } else {
            var art = cover(comic.id, 260);
            if (comic.pages > 0 && comic.page > 0) {
                art.appendChild(band(comic.page, comic.pages));
            }
            node.appendChild(art);
        }
        var name = document.createElement('div');
        name.className = 'name';
        name.textContent = comic.title;
        node.appendChild(name);
        var meta = document.createElement('div');
        meta.className = 'meta';
        if (comic.pdf) {
            meta.textContent = 'PDF book';
        } else if (comic.pages > 0) {
            meta.textContent = comic.page > 0
                ? 'Page ' + comic.page + ' of ' + comic.pages
                : comic.pages + ' pages';
        } else {
            meta.textContent = 'Unreadable archive';
        }
        node.appendChild(meta);
        return node;
    }

    function renderGrid() {
        var grid = el('grid');
        grid.innerHTML = '';
        var folders = data.folders || [];
        var comics = data.comics || [];
        var i;
        for (i = 0; i < folders.length; i++) {
            grid.appendChild(folderTile(folders[i]));
        }
        for (i = 0; i < comics.length; i++) {
            grid.appendChild(comicTile(comics[i]));
        }
        var empty = el('empty');
        if (!folders.length && !comics.length) {
            empty.textContent = query
                ? 'Nothing on this shelf matches \u201c' + query + '\u201d.'
                : 'Nothing on this shelf yet. Put .cbz, .cbr, .zip, .rar files or folders of '
                    + 'images in the library folder, and PDFs for the Books shelf.';
            toggle(empty, true);
        } else {
            toggle(empty, false);
        }
        toggle(el('note'), false);
    }

    function start() {
        var saved = null;
        try {
            saved = window.localStorage.getItem('panels.shelf');
        } catch (ignored) {
            saved = null;
        }
        shelf = saved === '1' ? 1 : 0;

        el('comics').onclick = function () {
            shelf = 0;
            dir = '';
            remember();
            load();
        };
        el('books').onclick = function () {
            shelf = 1;
            dir = '';
            remember();
            load();
        };
        el('up').onclick = function () {
            dir = data && data.upRel ? data.upRel : '';
            load();
        };
        el('find').oninput = function () {
            var value = el('find').value;
            window.clearTimeout(timer);
            timer = window.setTimeout(function () {
                query = value;
                load();
            }, 260);
        };
        el('find').onkeypress = function (event) {
            if (event.which === 13) {
                el('find').blur();
            }
        };
        load();
    }

    function remember() {
        try {
            window.localStorage.setItem('panels.shelf', shelf === 1 ? '1' : '0');
        } catch (ignored) {
            // Private browsing: the shelf just starts at Comics next time.
        }
    }

    start();
}());
