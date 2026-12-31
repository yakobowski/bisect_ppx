function tool_tip_element()
{
    var element = document.querySelector("#tool-tip");
    if (element === null) {
        element = document.createElement("div");
        element.id = "tool-tip";
        document.querySelector("body").appendChild(element);
    }

    return element;
};

var tool_tip = tool_tip_element();
var html = document.getElementsByTagName("html")[0];

function attach_tool_tip()
{
    document.querySelector("body").onmousemove = function (event)
    {
        var element = event.target;
        if (element.dataset.count === undefined && element.dataset.tooltip === undefined)
            element = event.target.parentNode;

        if (element.dataset.tooltip || (element.dataset.count && element.dataset.count !== "0")) {
            tool_tip.textContent = element.dataset.tooltip || element.dataset.count;
            tool_tip.classList.add("visible");

            if (event.clientY < html.clientHeight - 48)
                tool_tip.style.top = event.clientY + 7 + "px";
            else
                tool_tip.style.top = event.clientY - 32 + "px";

            tool_tip.style.left = event.clientX + 7 + "px";
        }
        else
            tool_tip.classList.remove("visible");
    }
};

attach_tool_tip();

function move_line_to_cursor(cursor_y, line_number)
{
    var id = "L" + line_number;

    var line_anchor =
      document.querySelector("a[id=" + id + "] + span");
    if (line_anchor === null)
        return;

    var line_y = line_anchor.getBoundingClientRect().top + 18;

    var y = window.scrollY;
    window.location = "#" + id;
    window.scrollTo(0, y + line_y - cursor_y);
};

function handle_navbar_clicks()
{
    var line_count = document.querySelectorAll("a[id]").length;
    var navbar = document.querySelector("#navbar");

    if (navbar === null)
        return;

    navbar.onclick = function (event)
    {
        event.preventDefault();

        var line_number =
          Math.floor(event.clientY / navbar.clientHeight * line_count + 1);

        move_line_to_cursor(event.clientY, line_number);
    };
};

handle_navbar_clicks();

function handle_line_number_clicks()
{
    document.querySelector("body").onclick = function (event)
    {
        if (event.target.tagName != "A")
          return;

        var line_number_location = event.target.href.search(/#L[0-9]+\$/);
        if (line_number_location === -1)
          return;

        var anchor = event.target.href.slice(line_number_location);

        event.preventDefault();

        var y = window.scrollY;
        window.location = anchor;
        window.scrollTo(0, y);
    };
};

handle_line_number_clicks();

function handle_collapsible_click()
{
    document.querySelectorAll("summary").forEach(
        function (summary)
        {
            summary.onclick = function (event)
            {
                var details = summary.parentElement;

                function update_collapsible_state() {
                    var collapsible_state = JSON.parse(localStorage.getItem("bisect_ppx_collapsible_state") || "{}");
                    document.querySelectorAll("#files details").forEach(function(d) {
                        var path = d.dataset.path;
                        if (path) {
                            collapsible_state[path] = d.hasAttribute('open') ? 'expanded' : 'collapsed';
                        }
                    });
                    localStorage.setItem("bisect_ppx_collapsible_state", JSON.stringify(collapsible_state));
                }

                var all_open = function (sub_details) {
                    var all_are_open = true;
                    for (let details of sub_details) {
                        all_are_open =
                            all_are_open &&
                            details.hasAttribute('open');
                    }
                    return all_are_open;
                };

                var all_toggle = function (sub_details, toggle) {
                    for (let details of sub_details) {
                        if (toggle)
                            details.removeAttribute('open');
                        else
                            details.setAttribute('open', '');
                    }
                };

                setTimeout(update_collapsible_state, 0);

                // ctrl-click toggles the state of the folder and all sub-folders, recursively:
                //  - if all sub-folders are opened, then all sub-folders are closed
                //  - if at least one sub-folder is closed (or the folder itself),
                //    then all sub-folders are opened
                if (event.ctrlKey) {
                    var sub_details = Array.prototype.slice.call(
                        details.querySelectorAll("details")
                    );
                    sub_details.push(details);
                    all_toggle(sub_details, all_open(sub_details));
                    return false;
                }

                // shift-click toggles the state of all immediate sub-folders:
                //   - if the folder is closed, just open it
                //   - if the folder is opened:
                //     - if all sub-folders are opened, then all sub-folders are closed
                //     - if at least one sub-folder is closed, then all sub-folders are opened
                if (event.shiftKey && details.hasAttribute('open')) {
                    details.setAttribute('open', '');
                    var sub_details =
                        Array.prototype.filter.call(
                            details.querySelectorAll("details"),
                            function (sub_details) {
                                return sub_details.parentNode === details;
                            }
                        );
                    all_toggle(sub_details, all_open(sub_details));
                    return false;
                }
            };
        });
}

handle_collapsible_click();

// Colour legend of a source page: a button at the bottom right that opens the
// legend on hover and pins it open on click. The swatches use the CSS variables
// of the page, so they match its colours in both themes.
function add_legend()
{
    if (document.querySelector("#lines-layer") === null)
        return; // Not a source page

    var is_diff_view = document.body.dataset.diffView === 'true';

    function escape_html(text) {
        return text.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
    }

    // A code line sample: line_var is its background, point_var the highlight of
    // the character "f" (a coverage point); either may be null.
    function sample(line_var, point_var) {
        var line_style =
            line_var ? ' style="background-color: var(' + line_var + ')"' : '';
        var point =
            point_var ?
            '<span style="background-color: var(' + point_var + ')">f</span>' : 'f';
        return '<span class="legend-sample"' + line_style + '>let x = ' + point + ' y</span>';
    }

    function row(swatch, name, text) {
        return '<tr><td class="legend-swatch">' + swatch + '</td><td><b>' + name +
            '</b> &mdash; ' + text + '</td></tr>';
    }

    var points_intro =
        '<p>A <i>coverage point</i> is a location instrumented by bisect_ppx: an ' +
        'expression, a branch of a <code>match</code> or an <code>if</code>, a function ' +
        'body&hellip; Its counter is the number of times it was executed.</p>';

    var no_point_row = row(sample(null, null), 'no colour',
        'no coverage point on the line: blank line, comment, type or module ' +
        'declaration, code under <code>[@coverage off]</code>, or code that bisect_ppx ' +
        'does not instrument.');

    var end_of_line_note =
        '<p>A point located on the line break has no character to highlight, but it ' +
        'still counts in the colour of its line.</p>';

    var content;
    if (is_diff_view) {
        // The header tooltip is "Report 1: <file>\nReport 2: <file>".
        var reports = '';
        var header = document.querySelector("#header h2");
        if (header !== null && header.title)
            reports = '<p>' + header.title.split("\n").map(escape_html).join('<br/>') + '</p>';

        content =
            '<h3>Coverage diff legend</h3>' +
            '<p>The <b>1st</b> report is the first <code>.coverage</code> file given to ' +
            '<code>html-diff</code>, the <b>2nd</b> is the second one. A point is ' +
            '<i>covered</i> in a report when its counter there is at least 1.</p>' +
            reports +
            points_intro +
            '<h4>Line background: the kind of the points on the line</h4>' +
            '<table>' +
            row(sample('--both-color', null), 'green',
                'every point of the line is covered in both reports.') +
            row(sample('--new-color', null), 'very pale green',
                'every point of the line is <b>newly covered</b>: not covered in the 1st ' +
                'report, covered in the 2nd.') +
            row(sample('--lost-color', null), 'orange',
                'every point of the line is <b>no longer covered</b>: covered in the 1st ' +
                'report, not in the 2nd.') +
            row(sample('--none-color', null), 'red',
                'no point of the line is covered, in either report.') +
            row(sample('--mixed-color', null), 'violet',
                'the line has points of several kinds, for instance one covered in both ' +
                'reports and one covered in neither. Hover the <b>line number</b> for the ' +
                'number of points of each kind: <code>Mixed coverage: a both, b only 1st, ' +
                'c only 2nd, d neither</code>.') +
            no_point_row +
            '</table>' +
            '<h4>Highlighted character: one coverage point</h4>' +
            '<p>The first character of each coverage point is highlighted with the ' +
            'colour of <b>the kind of that point</b>. The highlight is translucent, drawn ' +
            'over the line background. On a line whose points are all of one kind, it is ' +
            'a darker shade of the line colour. On a violet line, each character shows ' +
            'the kind of its own point. Hover the character for its counters ' +
            '<code>1st -&gt; 2nd</code>; a single number means that they are equal.</p>' +
            '<table>' +
            row(sample('--both-color', '--both-number-color'), 'green',
                'covered in both reports: <code>a -&gt; b</code>, or <code>a</code> when ' +
                'the counters are equal.') +
            row(sample('--new-color', '--new-number-color'), 'pale green',
                'newly covered: <code>0 -&gt; b</code>.') +
            row(sample('--lost-color', '--lost-number-color'), 'orange',
                'no longer covered: <code>a -&gt; 0</code>.') +
            row(sample('--none-color', '--none-number-color'), 'red',
                'covered in neither report: both counters are 0, no tooltip.') +
            row(sample('--mixed-color', '--none-number-color') + '<br/>' +
                sample('--mixed-color', '--both-number-color'), 'on a violet line',
                'the same highlights, drawn over the violet background.') +
            '</table>' +
            end_of_line_note +
            '<h4>Left margin strip</h4>' +
            '<p>A map of the whole file; click it to jump to that height. It marks the ' +
            'orange lines in orange and the very pale green lines in very pale green. ' +
            'The other lines are not marked.</p>' +
            '<h4>Pairing of the points</h4>' +
            '<p>The page shows the points of the 1st report, at their positions in the ' +
            'source; the counter of the 2nd report shown for a point is the one of the ' +
            'point with the same index in the file. This is exact when both reports ' +
            'instrument the same source. In a file modified between the two reports, ' +
            'the points shift and the pairing, the colours and the counts of the page ' +
            'are wrong.</p>';
    }
    else {
        content =
            '<h3>Coverage legend</h3>' +
            points_intro +
            '<h4>Line background: the points on the line</h4>' +
            '<table>' +
            row(sample('--visited-color', null), 'green',
                'every point of the line was executed at least once.') +
            row(sample('--somevisited-color', null), 'yellow',
                'some points of the line were executed, others never.') +
            row(sample('--unvisited-color', null), 'red',
                'no point of the line was ever executed.') +
            no_point_row +
            '</table>' +
            '<h4>Highlighted character: one coverage point</h4>' +
            '<p>The first character of each coverage point is highlighted with the ' +
            'status of that point, translucent over the line background. On a yellow ' +
            'line, the characters show which points were executed and which were not. ' +
            'Hover a green character for its counter.</p>' +
            '<table>' +
            row(sample('--visited-color', '--visited-number-color') + '<br/>' +
                sample('--somevisited-color', '--visited-number-color'), 'green',
                'executed; the tooltip gives the number of executions.') +
            row(sample('--unvisited-color', '--unvisited-number-color') + '<br/>' +
                sample('--somevisited-color', '--unvisited-number-color'), 'red',
                'never executed: the counter is 0, no tooltip.') +
            '</table>' +
            end_of_line_note +
            '<h4>Left margin strip</h4>' +
            '<p>A map of the whole file; click it to jump to that height. Its red marks ' +
            'are the red and yellow lines.</p>';
    }

    var legend = document.createElement("div");
    legend.id = "legend";
    legend.innerHTML =
        '<div id="legend-panel">' + content + '</div>' +
        '<span id="legend-button" title="Hover to show the legend, click to pin it open">Legend</span>';
    document.querySelector("body").appendChild(legend);

    legend.querySelector("#legend-button").onclick = function ()
    {
        legend.classList.toggle("pinned");
    };
}

add_legend();

function handle_settings_clicks()
{
    var show_empty_checkbox = document.querySelector("#show-empty-files-input");
    var tree_view_checkbox = document.querySelector("#tree-view-input");

    if (show_empty_checkbox === null)
        return; // Not on the index page

    var group_files_checkbox = document.querySelector("#group-files-input");
    var sorting_radios = document.querySelectorAll("#sorting-options input");

    var files_container = document.querySelector("#files");
    // Clone elements to keep originals pristine
    var all_files = Array.prototype.slice.call(files_container.querySelectorAll("div[data-total]")).map(function (el) {
        return el.cloneNode(true);
    });

    function get_stats(el) {
        var stats_span = el.querySelector("span.stats");
        var stats_text = stats_span.textContent;
        var is_diff_view = document.body.dataset.diffView === 'true';

        if (is_diff_view) {
            var matches = stats_text.match(/\((\d+),\s*\+(\d+),\s*-(\d+),\s*(\d+)\)/);
            if (matches) {
                return {
                    both: parseInt(matches[1]),
                    only2: parseInt(matches[2]),
                    only1: parseInt(matches[3]),
                    neither: parseInt(matches[4]),
                    total: parseInt(matches[1]) + parseInt(matches[2]) + parseInt(matches[3]) + parseInt(matches[4])
                };
            }
            return { both: 0, only2: 0, only1: 0, neither: 0, total: 0 };
        } else {
            var matches = stats_text.match(/\((\d+)\s*\/\s*(\d+)\)/);
            if (matches) {
                return {
                    visited: parseInt(matches[1]),
                    total: parseInt(matches[2])
                };
            }
            return { visited: 0, total: 0 };
        }
    }

    function render() {
        var show_empty = show_empty_checkbox.checked;
        var use_tree_view = tree_view_checkbox.checked;
        var group_files = group_files_checkbox.checked;
        var sorting = document.querySelector("#sorting-options input:checked").value;
        var is_diff_view = document.body.dataset.diffView === 'true';

        var visible_files = all_files.filter(function(el) {
            return show_empty || el.dataset.total !== '0';
        });

        var get_sort_key = function(item, type_or_sort_override) {
            var is_file_element = item.hasOwnProperty('element') || item.hasOwnProperty('name');
            var is_dir_element = item.hasOwnProperty('dirs');

            var sort_type;
            var type;
            if (typeof type_or_sort_override === 'string') {
                if (['nb-statements', 'coverage', 'filename'].indexOf(type_or_sort_override) !== -1) {
                    sort_type = type_or_sort_override;
                    type = is_file_element ? 'file' : (is_dir_element ? 'directory' : 'flat');
                } else {
                    sort_type = sorting;
                    type = type_or_sort_override;
                }
            } else {
                sort_type = sorting;
                type = is_file_element ? 'file' : (is_dir_element ? 'directory' : 'flat');
            }


            switch (sort_type) {
                case 'nb-statements':
                    if (type === 'file') return -item.statements;
                    if (type === 'directory') return -item.stats.total;
                    return -parseInt(item.dataset.statements);
                case 'coverage':
                    if (type === 'file') return -item.coverage;
                    if (type === 'directory') {
                        var percentage = 0;
                        if (is_diff_view) {
                            if (item.stats.total > 0) {
                                percentage = 100 * (item.stats.both + item.stats.only2) / item.stats.total;
                            }
                        } else {
                            if (item.stats.total > 0) {
                                percentage = 100 * item.stats.visited / item.stats.total;
                            }
                        }
                        return -percentage;
                    }
                    return -parseFloat(item.dataset.coverage);
                case 'lost':
                    if (type === 'file') return -get_stats(item.element).only1;
                    if (type === 'directory') return -item.stats.only1;
                    return -get_stats(item).only1;
                case 'new':
                    if (type === 'file') return -get_stats(item.element).only2;
                    if (type === 'directory') return -item.stats.only2;
                    return -get_stats(item).only2;
                case 'filename':
                default:
                    if (type === 'file') return item.name.toLowerCase();
                    if (type === 'directory') return item.toLowerCase();
                    var link = item.querySelector("a");
                    var dirname_span = link.querySelector("span.dirname");
                    var dirname = dirname_span ? dirname_span.textContent : "";
                    var basename = link.lastChild.textContent;
                    return (dirname + basename).toLowerCase();
            }
        }

        if (use_tree_view) {
            var tree;
            if (is_diff_view) {
                tree = { dirs: {}, files: [], stats: { both: 0, only1: 0, only2: 0, neither: 0, total: 0 } };
            } else {
                tree = { dirs: {}, files: [], stats: { visited: 0, total: 0 } };
            }

            visible_files.forEach(function(file_element) {
                var link = file_element.querySelector("a");
                var dirname_span = link.querySelector("span.dirname");
                var dirname = dirname_span ? dirname_span.textContent : "";
                var basename = link.lastChild.textContent;
                var path = dirname + basename;

                var stats = get_stats(file_element);

                var path_components = path.split('/').filter(function(c) { return c.length > 0; });

                var current_level = tree;
                if (is_diff_view) {
                    tree.stats.both += stats.both;
                    tree.stats.only1 += stats.only1;
                    tree.stats.only2 += stats.only2;
                    tree.stats.neither += stats.neither;
                } else {
                    tree.stats.visited += stats.visited;
                }
                tree.stats.total += stats.total;

                for (var j = 0; j < path_components.length - 1; j++) {
                    var dir = path_components[j];
                    if (!current_level.dirs[dir]) {
                        if (is_diff_view) {
                            current_level.dirs[dir] = { dirs: {}, files: [], stats: { both: 0, only1: 0, only2: 0, neither: 0, total: 0 } };
                        } else {
                            current_level.dirs[dir] = { dirs: {}, files: [], stats: { visited: 0, total: 0 } };
                        }
                    }
                    current_level = current_level.dirs[dir];
                    if (is_diff_view) {
                        current_level.stats.both += stats.both;
                        current_level.stats.only1 += stats.only1;
                        current_level.stats.only2 += stats.only2;
                        current_level.stats.neither += stats.neither;
                    } else {
                        current_level.stats.visited += stats.visited;
                    }
                    current_level.stats.total += stats.total;
                }

                var filename = path_components.length > 0 ? path_components[path_components.length - 1] : basename;
                current_level.files.push({
                    element: file_element,
                    name: filename,
                    statements: parseInt(file_element.dataset.statements),
                    coverage: parseFloat(file_element.dataset.coverage)
                });
            });

            var collapsible_state = JSON.parse(localStorage.getItem("bisect_ppx_collapsible_state") || "{}");

            function render_tree_node(node, name, path) {
                var dir_html = "";
                var sorted_dirs = Object.keys(node.dirs).sort(function(a, b) {
                    if (sorting === 'filename') {
                        return a.localeCompare(b);
                    }
                    var val_a = get_sort_key(node.dirs[a], 'directory');
                    var val_b = get_sort_key(node.dirs[b], 'directory');
                    if (val_a < val_b) return -1;
                    if (val_a > val_b) return 1;
                    return a.localeCompare(b); // secondary sort by name
                });

                var current_path = path ? path + '/' + name : name;

                sorted_dirs.forEach(function(dir_name) {
                    dir_html += render_tree_node(node.dirs[dir_name], dir_name, current_path);
                });

                var file_html = "";
                node.files.sort(function(a, b) {
                    if (sorting === 'filename') {
                        return a.name.localeCompare(b.name);
                    }
                    var val_a = get_sort_key(a, 'file');
                    var val_b = get_sort_key(b, 'file');
                    if (val_a < val_b) return -1;
                    if (val_a > val_b) return 1;
                    return a.name.localeCompare(b.name); // secondary sort by name
                }).forEach(function(file) {
                    var new_file_element = file.element.cloneNode(true);
                    var link = new_file_element.querySelector("a");
                    var dirname_span = link.querySelector("span.dirname");
                    if (dirname_span) {
                        dirname_span.textContent = "";
                    }

                    var indicator_html = '<span class="summary-indicator"></span>';
                    new_file_element.insertAdjacentHTML('afterbegin', indicator_html);

                    file_html += new_file_element.outerHTML;
                });

                if (group_files && dir_html !== "" && file_html !== "") {
                    var file_stats;
                    if (is_diff_view) {
                        file_stats = { both: 0, only1: 0, only2: 0, neither: 0, total: 0 };
                    } else {
                        file_stats = { visited: 0, total: 0 };
                    }

                    node.files.forEach(function(file) {
                        var stats = get_stats(file.element);
                        if (is_diff_view) {
                            file_stats.both += stats.both;
                            file_stats.only1 += stats.only1;
                            file_stats.only2 += stats.only2;
                            file_stats.neither += stats.neither;
                            file_stats.total += stats.total;
                        } else {
                            file_stats.visited += stats.visited;
                            file_stats.total += stats.total;
                        }
                    });

                    var file_percentage_text = '0%';
                    if (file_stats.total > 0) {
                        if (is_diff_view) {
                            var v1 = Math.floor(100 * (file_stats.both + file_stats.only1) / file_stats.total);
                            var v2 = Math.floor(100 * (file_stats.both + file_stats.only2) / file_stats.total);
                            file_percentage_text = v1 + '% -> ' + v2 + '%';
                        } else {
                            var p = Math.floor(100 * file_stats.visited / file_stats.total);
                            file_percentage_text = p + '%';
                        }
                    }

                    var file_meter_html = '';
                    var file_stats_text = '';
                    if (is_diff_view) {
                        var p_both = Math.floor(100 * file_stats.both / file_stats.total);
                        var p_new = Math.floor(100 * file_stats.only2 / file_stats.total);
                        var p_lost = Math.floor(100 * file_stats.only1 / file_stats.total);
                        file_meter_html = '<span class="both" style="width: ' + p_both + '%"></span>' +
                                          '<span class="new" style="width: ' + p_new + '%"></span>' +
                                          '<span class="lost" style="width: ' + p_lost + '%"></span>';
                        file_stats_text = '(' + file_stats.both + ', +' + file_stats.only2 + ', -' + file_stats.only1 + ', ' + file_stats.neither + ')';
                    } else {
                        var p = Math.floor(100 * file_stats.visited / file_stats.total);
                        file_meter_html = '<span class="covered" style="width: ' + p + '%"></span>';
                        file_stats_text = '(' + file_stats.visited + ' / ' + file_stats.total + ')';
                    }

                    var files_path = (current_path ? current_path + '/' : '') + '(files)';
                    var files_open_attr;
                    if (collapsible_state[files_path] === 'collapsed') {
                        files_open_attr = '';
                    } else if (collapsible_state[files_path] === 'expanded') {
                        files_open_attr = 'open';
                    } else {
                        files_open_attr = ''; // Default collapsed
                    }

                    file_html = '<details data-path="' + files_path + '" ' + files_open_attr + '>' +
                        '<summary>' +
                        '<span class="summary-indicator"></span>' +
                        '<div class="directory">' +
                        '<span class="meter">' +
                        file_meter_html +
                        '</span>' +
                        '<span class="percentage">' + file_percentage_text + ' <span class="stats">' + file_stats_text + '</span></span>' +
                        '<span class="dirname">(files)</span>' +
                        '</div>' +
                        '</summary>' +
                        file_html +
                        '</details>';
                }

                var percentage_text = '0%';
                var meter_html = '';
                var stats_text = '';
                if (node.stats.total > 0) {
                    if (is_diff_view) {
                        var v1 = Math.floor(100 * (node.stats.both + node.stats.only1) / node.stats.total);
                        var v2 = Math.floor(100 * (node.stats.both + node.stats.only2) / node.stats.total);
                        percentage_text = v1 + '% -> ' + v2 + '%';
                        var p_both = Math.floor(100 * node.stats.both / node.stats.total);
                        var p_new = Math.floor(100 * node.stats.only2 / node.stats.total);
                        var p_lost = Math.floor(100 * node.stats.only1 / node.stats.total);
                        meter_html = '<span class="both" style="width: ' + p_both + '%"></span>' +
                                     '<span class="new" style="width: ' + p_new + '%"></span>' +
                                     '<span class="lost" style="width: ' + p_lost + '%"></span>';
                        stats_text = '(' + node.stats.both + ', +' + node.stats.only2 + ', -' + node.stats.only1 + ', ' + node.stats.neither + ')';
                    } else {
                        var p = Math.floor(100 * node.stats.visited / node.stats.total);
                        percentage_text = p + '%';
                        meter_html = '<span class="covered" style="width: ' + p + '%"></span>';
                        stats_text = '(' + node.stats.visited + ' / ' + node.stats.total + ')';
                    }
                }

                if (name === null) { // Root
                    if (is_diff_view) {
                        return '<details open>' +
                            '<summary>' +
                            '<span class="summary-indicator"></span>' +
                            '<div class="directory">' +
                            '<span class="meter">' +
                            meter_html +
                            '</span>' +
                            '<span class="percentage">' + percentage_text + ' <span class="stats">' + stats_text + '</span></span>' +
                            '<span class="dirname">(root)</span>' +
                            '</div>' +
                            '</summary>' +
                            dir_html + file_html +
                            '</details>';
                    }
                    return dir_html + file_html;
                }

                var open_attr;
                if (collapsible_state[current_path] === 'collapsed') {
                    open_attr = '';
                } else if (collapsible_state[current_path] === 'expanded') {
                    open_attr = 'open';
                } else {
                    var has_subdirs = sorted_dirs.length > 0;
                    if(has_subdirs) {
                        open_attr = 'open'; // Default open
                    } else {
                        open_attr = '';
                    }
                }

                return '<details data-path="' + current_path + '" ' + open_attr + '>' +
                    '<summary>' +
                    '<span class="summary-indicator"></span>' +
                    '<div class="directory">' +
                    '<span class="meter">' +
                    meter_html +
                    '</span>' +
                    '<span class="percentage">' + percentage_text + ' <span class="stats">' + stats_text + '</span></span>' +
                    '<span class="dirname">' + name + '/</span>' +
                    '</div>' +
                    '</summary>' +
                    dir_html + file_html +
                    '</details>';
            }

            files_container.innerHTML = render_tree_node(tree, null, null);

        } else { // flat view
            visible_files.sort(function(a, b) {
                var val_a = get_sort_key(a);
                var val_b = get_sort_key(b);

                if (sorting === 'filename') {
                    return val_a.localeCompare(val_b);
                }

                if (val_a < val_b) return -1;
                if (val_a > val_b) return 1;

                // secondary sort by name
                var name_a = get_sort_key(a, 'filename');
                var name_b = get_sort_key(b, 'filename');
                return name_a.localeCompare(name_b);
            });

            files_container.innerHTML = "";
            visible_files.forEach(function(el) {
                files_container.appendChild(el);
            });
        }
        handle_collapsible_click();
    }

    show_empty_checkbox.onchange = function () {
        localStorage.setItem("show-empty-files", show_empty_checkbox.checked);
        render();
    };

    tree_view_checkbox.onchange = function () {
        localStorage.setItem("tree-view", tree_view_checkbox.checked);
        group_files_checkbox.disabled = !tree_view_checkbox.checked;
        render();
    };

    group_files_checkbox.onchange = function () {
        localStorage.setItem("group-files", group_files_checkbox.checked);
        render();
    };

    sorting_radios.forEach(function (radio) {
        radio.onchange = function () {
            localStorage.setItem("sorting", this.value);
            render();
        };
    });

    var show_empty_files = localStorage.getItem("show-empty-files");
    if (show_empty_files === null) show_empty_files = "false";
    show_empty_checkbox.checked = show_empty_files === "true";

    var tree_view = localStorage.getItem("tree-view");
    if (tree_view === null) tree_view = document.body.dataset.treeView === "true" ? "true" : "false";
    tree_view_checkbox.checked = tree_view === "true";
    group_files_checkbox.disabled = !tree_view_checkbox.checked;

    var group_files = localStorage.getItem("group-files");
    if (group_files === null) group_files = "true";
    group_files_checkbox.checked = group_files === "true";

    var sorting = localStorage.getItem("sorting");
    if (sorting === null) sorting = "filename";
    var sorting_radio = document.querySelector("#" + sorting + "-sort");
    if (sorting_radio) {
        sorting_radio.checked = true;
    } else {
        document.querySelector("#filename-sort").checked = true;
    }

    render();
};

handle_settings_clicks();

// The tests of a source page: {names, labels, urls, sets}, where sets are lists
// of indices into names.
function page_tests()
{
    var data = window.bisect_tests;
    var table = window.bisect_test_table;
    // Pages of older reports have their own names, labels and urls.
    if (data === undefined || data.ids === undefined || table === undefined)
        return data;
    // Lists are runs of consecutive integers, see runs_json in html.ml.
    function expand_runs(runs) {
        var ints = [];
        var previous = 0;
        for (var i = 0; i < runs.length; i += 2) {
            var first = previous + runs[i], last = first + runs[i + 1];
            for (var x = first; x <= last; x++)
                ints.push(x);
            previous = last;
        }
        return ints;
    }
    // The ids are ranks in table.
    var ids = expand_runs(data.ids);
    function column(values) {
        return ids.map(function (id) { return values[id]; });
    }
    return {
        names: column(table.names),
        labels: column(table.labels),
        urls: column(table.urls),
        sets: data.sets.map(expand_runs)
    };
}

// Tests of a zone of code. Source pages written with per-test data define
// window.bisect_tests (see page_tests), and each line number visited by a test
// carries data-tests, the index of its set of tests in sets.
// Click a line number to select it, shift-click to extend the selection to a
// zone: the panel lists the tests that visited it, with the number of its
// lines each one covers. Click a test to highlight all the lines it covers.
function handle_test_zones()
{
    var data = page_tests();
    var line_numbers_element = document.querySelector("#line-numbers");
    if (data === undefined || line_numbers_element === null)
        return;

    var numbers = line_numbers_element.querySelectorAll("a");
    var line_spans = [];
    document.querySelectorAll("#lines-layer a[id]").forEach(function (a) {
        line_spans.push(a.nextElementSibling);
    });
    // set_of_line[i] = set index of line i + 1, or -1.
    var set_of_line = [];
    // visits_of_line[i] = visits of line i + 1 (largest count of its points,
    // over all tests), or 0. Per-test counts are not recorded.
    var visits_of_line = [];
    numbers.forEach(function (a) {
        set_of_line.push(a.dataset.tests === undefined ? -1 : +a.dataset.tests);
        visits_of_line.push(a.dataset.visits === undefined ? 0 : +a.dataset.visits);
    });

    var panel = document.createElement("div");
    panel.id = "tests-panel";
    panel.innerHTML =
        '<div class="tests-header">' +
        '<span class="tests-title"></span>' +
        '<button class="tests-close" title="Close">&times;</button>' +
        '</div>' +
        '<input class="tests-filter" type="search" placeholder="filter tests"/>' +
        '<div class="tests-summary"></div>' +
        '<ol class="tests-list"></ol>' +
        '<div class="tests-resize" title="Drag to resize"></div>';
    document.querySelector("body").appendChild(panel);

    // Resizing: drag the left edge. The width is kept across pages.
    var saved_width = localStorage.getItem("tests-panel-width");
    if (saved_width !== null)
        panel.style.width = saved_width;
    panel.querySelector(".tests-resize").onmousedown = function (event) {
        event.preventDefault();
        var start_x = event.clientX;
        var start_width = panel.getBoundingClientRect().width;
        var right = window.innerWidth - panel.getBoundingClientRect().right;
        document.body.classList.add("tests-resizing");
        function move(event) {
            var min = 16 * parseFloat(getComputedStyle(panel).fontSize);
            var max = window.innerWidth - right - 20;
            var width = Math.max(min, Math.min(max, start_width + start_x - event.clientX));
            panel.style.width = width + "px";
        }
        function up() {
            document.removeEventListener("mousemove", move);
            document.removeEventListener("mouseup", up);
            document.body.classList.remove("tests-resizing");
            localStorage.setItem("tests-panel-width", panel.style.width);
        }
        document.addEventListener("mousemove", move);
        document.addEventListener("mouseup", up);
    };
    var title = panel.querySelector(".tests-title");
    var summary = panel.querySelector(".tests-summary");
    var list = panel.querySelector(".tests-list");
    var filter = panel.querySelector(".tests-filter");

    var anchor = null;
    var zone = null;
    var focused = -1;

    function mark(cls, predicate) {
        for (var i = 0; i < numbers.length; i++) {
            var on = predicate(i + 1);
            numbers[i].classList.toggle(cls, on);
            if (line_spans[i])
                line_spans[i].classList.toggle(cls, on);
        }
    }

    function focus_test(id) {
        focused = (focused === id) ? -1 : id;
        mark("test-hit", function (line) {
            var set = set_of_line[line - 1];
            return focused !== -1 && set !== -1 &&
                data.sets[set].indexOf(focused) !== -1;
        });
        render();
    }

    function render() {
        if (zone === null) {
            panel.classList.remove("visible");
            return;
        }
        var first = zone[0], last = zone[1];
        var counts = {};
        var instrumented = 0;
        var max_visits = 0, max_line = first;
        for (var line = first; line <= last; line++) {
            var set = set_of_line[line - 1];
            if (set === -1)
                continue;
            instrumented++;
            if (visits_of_line[line - 1] > max_visits) {
                max_visits = visits_of_line[line - 1];
                max_line = line;
            }
            data.sets[set].forEach(function (id) {
                counts[id] = (counts[id] || 0) + 1;
            });
        }
        var ids = Object.keys(counts).map(Number);
        ids.sort(function (a, b) {
            return counts[b] - counts[a] ||
                (data.names[a] < data.names[b] ? -1 : 1);
        });
        title.textContent = first === last ?
            "Line " + first : "Lines " + first + "–" + last;
        var visits_text = "";
        if (max_visits > 0)
            visits_text = (first === last ? "" : "most visited: line " + max_line + ", ") +
                max_visits.toLocaleString("en-US") + " visit" +
                (max_visits === 1 ? "" : "s") + " (all tests). ";
        summary.textContent = visits_text +
            ids.length + " test" + (ids.length === 1 ? "" : "s") +
            " on " + instrumented + " covered line" +
            (instrumented === 1 ? "" : "s") +
            " (" + data.names.length + " in this file)";
        var text = filter.value.toLowerCase();
        list.textContent = "";
        ids.forEach(function (id) {
            if (text && data.names[id].toLowerCase().indexOf(text) === -1)
                return;
            var item = document.createElement("li");
            if (id === focused)
                item.classList.add("focused");
            // Covered lines of the zone visited by the test: meaningless (1/1)
            // when the zone has a single covered line.
            var count = document.createElement("span");
            count.className = "tests-count";
            count.textContent = instrumented > 1 ? counts[id] + "/" + instrumented : "";
            // The name links to the test when there is a URL for it; a click
            // elsewhere on the row highlights the lines of the test.
            var url = data.urls && data.urls[id];
            var name = document.createElement(url ? "a" : "span");
            name.className = "tests-name";
            name.textContent = data.labels ? data.labels[id] : data.names[id];
            name.title = data.names[id];
            if (url) {
                name.href = url;
                name.target = "_blank";
                name.rel = "noopener";
            }
            item.title = "Click to highlight the lines of this test";
            item.appendChild(count);
            item.appendChild(name);
            item.onclick = function (event) {
                if (event.target.tagName !== "A")
                    focus_test(id);
            };
            list.appendChild(item);
        });
        panel.classList.add("visible");
    }

    function select(line, extend) {
        if (extend && anchor !== null)
            zone = [Math.min(anchor, line), Math.max(anchor, line)];
        else {
            anchor = line;
            zone = [line, line];
        }
        mark("in-zone", function (l) { return l >= zone[0] && l <= zone[1]; });
        render();
    }

    line_numbers_element.addEventListener("click", function (event) {
        if (event.target.tagName !== "A")
            return;
        var line = Array.prototype.indexOf.call(numbers, event.target) + 1;
        if (line <= 0)
            return;
        event.preventDefault();
        select(line, event.shiftKey);
    });

    filter.oninput = render;

    panel.querySelector(".tests-close").onclick = function () {
        zone = null;
        anchor = null;
        mark("in-zone", function () { return false; });
        if (focused !== -1)
            focus_test(focused);
        render();
    };
};

handle_test_zones();
