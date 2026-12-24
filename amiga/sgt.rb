# sgt.rb - Sergeant for AmigaOS: a keyboard-driven directory navigator
#
# The Amiga edition of Sergeant (https://github.com/biscoitinho/Sergeant),
# written for mruby on AmigaOS 3.x: it needs mruby with Amiga::Console
# (https://github.com/biscoitinho/mruby-amiga, release 3 or newer).
#
#   mruby sgt.rb            start in the current directory
#   mruby sgt.rb Work:      start somewhere else
#
# Press m inside for the keys.

C = Amiga::Console
SGT_VERSION = '1.1'

# ---------------------------------------------------------------- paths
#
# AmigaDOS paths are "Volume:dir/dir/name".  Ruby's File.dirname and
# File.join think in Unix paths, so sgt has its own small helpers.

module AmigaPath
  # "Work:" and "Work:a" + "x" -> "Work:x", "Work:a/x"
  def self.join(dir, name)
    dir.end_with?(':') || dir.end_with?('/') ? dir + name : "#{dir}/#{name}"
  end

  # The directory above, nil at the root of a volume
  def self.parent(path)
    return nil if path.end_with?(':')
    slash = path.rindex('/')
    return path[0...slash] if slash
    colon = path.index(':')
    colon ? path[0..colon] : nil
  end

  def self.basename(path)
    cut = path.rindex('/') || path.index(':')
    cut ? path[(cut + 1)..-1] : path
  end

  # "Work:a/b/" -> "Work:a/b"; a relative path is taken from the current dir
  def self.clean(path)
    path = path[0...-1] while path.length > 1 && path.end_with?('/')
    path = join(Dir.pwd, path) unless path.include?(':')
    path
  end

  # Is path inside dir (or dir itself)?  Names are case-insensitive.
  def self.inside?(path, dir)
    p = path.downcase
    d = dir.downcase
    p == d || p.start_with?(d.end_with?(':') ? d : "#{d}/")
  end
end

# ---------------------------------------------------------------- file work

module FileOps
  BUF = 32 * 1024

  def self.copy_file(src, dst)
    File.open(src, 'rb') do |i|
      File.open(dst, 'wb') do |o|
        while (chunk = i.read(BUF))
          o.write(chunk)
        end
      end
    end
  end

  def self.copy(src, dst)
    if File.directory?(src)
      Dir.mkdir(dst) unless File.directory?(dst)
      Dir.entries(src).each do |n|
        next if n == '.' || n == '..'
        copy(AmigaPath.join(src, n), AmigaPath.join(dst, n))
      end
    else
      copy_file(src, dst)
    end
  end

  def self.delete(path)
    if File.directory?(path)
      Dir.entries(path).each do |n|
        next if n == '.' || n == '..'
        delete(AmigaPath.join(path, n))
      end
      Dir.rmdir(path)
    else
      File.delete(path)
    end
  end

  # Rename where possible; between volumes copy, then delete.
  def self.move(src, dst)
    File.rename(src, dst)
  rescue SystemCallError
    raise unless File.exist?(src) && !File.exist?(dst)
    copy(src, dst)
    delete(src)
  end

  # Total size of the files in a list of paths (directories counted in)
  def self.total(paths)
    stats(paths)[0]
  end

  # [bytes, files, directories] under a list of paths
  def self.stats(paths)
    bytes = files = dirs = 0
    paths.each do |path|
      if File.directory?(path)
        names = Dir.entries(path).reject { |n| n == '.' || n == '..' } rescue []
        b, f, d = stats(names.map { |n| AmigaPath.join(path, n) })
        bytes += b
        files += f
        dirs += d + 1
      else
        bytes += (File.size(path) rescue 0)
        files += 1
      end
    end
    [bytes, files, dirs]
  end
end

# ---------------------------------------------------------------- disks

module Disk
  # One line of the Info command.  The Info of AmigaOS 3.x gives the size
  # (976M) and the used and free space in blocks:
  #   DH0:      976M   512000   488000  51%   0  Read/Write  System
  # other versions give all three as sizes and add a Type column:
  #   DH0:   235.9G    67.0G   168.8G  28%    0 read/write FFS  System
  LINE = %r{\A(\S+:)\s+(\S+)\s+(\S+)\s+(\S+)\s+(\d+)%\s+\d+\s+(read/write|read only|validating|write protected)\s+(.*)\z}i
  UNIT = { '' => 1, 'B' => 1, 'K' => 1024, 'M' => 1024**2, 'G' => 1024**3, 'T' => 1024**4 }

  # "235.9G" -> bytes, nil for a bare number (a count of blocks)
  def self.bytes(text)
    m = /\A(\d+)(?:\.(\d+))?([BKMGT])\z/i.match(text)
    return nil unless m
    unit = UNIT[m[3].upcase]
    frac = m[2] ? m[2].to_i * unit / 10**m[2].length : 0
    m[1].to_i * unit + frac
  end

  # The disk a path is on: { device:, name:, size:, used:, free:, percent:,
  # state: } (sizes in bytes), or nil when Info cannot tell
  def self.info(path)
    vol = path[0..path.index(':')]
    out = `Info "#{vol}"`
    typed = out.lines.any? { |l| l =~ /\AUnit\b.*\bType\b/ }
    out.each_line do |l|
      m = LINE.match(l.chomp.strip)
      next unless m && (size = bytes(m[2]))
      used = bytes(m[3])
      free = bytes(m[4])
      unless used && free                      # blocks
        all_b = m[3].to_i + m[4].to_i
        used = all_b > 0 ? size * m[3].to_i / all_b : 0
        free = size - used
      end
      name = m[7].strip
      name = name.sub(/\A\S+\s*/, '') if typed  # drop the Type column
      return { device: m[1], name: name, size: size, used: used, free: free,
               percent: m[5].to_i, state: m[6] }
    end
    nil
  end
end

# 3000 -> "2.9K"; integers only, so no float maths is needed
def human_size(n)
  return n.to_s if n < 1024
  units = %w[K M G]
  units.each_with_index do |u, i|
    div = 1024**(i + 1)
    next unless n < div * 1024 || i == units.size - 1
    return "#{n * 10 / div / 10}.#{n * 10 / div % 10}#{u}" if n < div * 10
    return "#{(n + div / 2) / div}#{u}"
  end
end

# ---------------------------------------------------------------- the app

class Sergeant
  Item = Struct.new(:name, :path, :dir, :size, :note)

  # Bars in the text pen on the shine pen (black on white on a standard
  # Workbench): pens 1 and 2 are the pair every palette keeps readable,
  # and the bars stand apart from the cursor bar (inverse text).  Key caps
  # the other way round.
  BAR = C.style(fg: 1, bg: 2)
  BAR_BOLD = C.style(:bold, fg: 1, bg: 2)
  KEYCAP = C.style(:bold, fg: 2, bg: 1)

  def initialize(start)
    @dir = start             # nil: the list of volumes and assigns
    @sel = 0
    @top = 0
    @marked = {}             # path => true, kept while moving around
    @clip = nil              # [:copy or :cut, [paths]]
    @filter = nil
    @msg = nil
    @show_sizes = true
    read_size
    load_items
  end

  # The window size.  sgt leaves the last two columns empty: ViNCEd (the
  # Shell window of many setups) scrolls the window sideways as soon as
  # the cursor gets to the last column, and the whole screen would shift.
  def read_size
    @rows, @cols = C.size
    @cols -= 2
  end

  def run
    C.raw_mode do
      begin
        loop do
          draw
          break unless handle(C.getkey)
        end
      ensure
        C.write(C.show_cursor + C.style + C.clear)
      end
    end
    @dir
  end

  # ------------------------------------------------------------ listing

  def load_items(keep = nil)
    @items = @dir ? dir_items : volume_items
    @items = @items.select { |i| i.path.nil? || i.name.downcase.include?(@filter.downcase) } if @filter
    # start on the first real entry, not on "/"
    @sel = @items.size > 1 && @items[0].path.nil? ? 1 : 0
    if keep
      idx = @items.index { |i| i.name.downcase == keep.downcase }
      @sel = idx if idx
    end
    @top = 0
  rescue SystemCallError => e
    @msg = "Can't read #{@dir}: #{e.message}"
    @items = []
  end

  # The first entry of every directory: "/" is the parent in AmigaDOS
  # (like ".." elsewhere); at the root of a volume it leads to the volume list
  def parent_item
    Item.new('/', nil, true, nil, AmigaPath.parent(@dir) ? 'parent' : 'volumes')
  end

  def dir_items
    list = Dir.entries(@dir).reject { |n| n == '.' || n == '..' }.map do |n|
      path = AmigaPath.join(@dir, n)
      if File.directory?(path)
        Item.new(n, path, true, nil)
      else
        Item.new(n, path, false, (File.size(path) rescue 0))
      end
    end
    [parent_item] + list.sort_by { |i| [i.dir ? 0 : 1, i.name.downcase] }
  end

  # Volumes and assigns, from the Assign command
  def volume_items
    vols = []
    `Assign VOLS`.each_line do |l|
      l = l.chomp
      next if l.empty? || l == 'Volumes:'
      name = l.sub(/ \[Mounted\]\z/, '')
      vols << Item.new(name, "#{name}:", true, nil, l.include?('[Mounted]') ? 'volume' : 'volume (not mounted)')
    end
    dirs = []
    `Assign DIRS`.each_line do |l|
      l = l.chomp
      next unless l =~ /\A(\S+)\s+(\S.*)\z/
      dirs << Item.new($1, "#{$1}:", true, nil, $2)
    end
    vols.sort_by { |i| i.name.downcase } + dirs.sort_by { |i| i.name.downcase }
  end

  def current
    @items[@sel]
  end

  # The marked paths, or the item under the cursor when nothing is marked
  def targets
    return @marked.keys unless @marked.empty?
    current && @dir && current.path ? [current.path] : []
  end

  # ------------------------------------------------------------ drawing

  # Screen layout: title bar, path line, the list, status line, key bar
  LIST_TOP = 3

  def list_rows
    @rows - 4
  end

  KEYS = [%w[Spc mark], %w[c copy], %w[x cut], %w[p paste], %w[d del],
          %w[n new], %w[r rename], %w[f filter]]
  KEYS_RIGHT = [%w[m help], %w[q quit]]

  def draw
    w = @cols
    out = C.hide_cursor + C.move(1, 1) + title_bar(w)

    @sel = @items.size - 1 if @sel >= @items.size
    @sel = 0 if @sel < 0
    @top = @sel if @sel < @top
    @top = @sel - list_rows + 1 if @sel >= @top + list_rows

    # path line, underlined: it doubles as the rule above the list
    info = []
    info << "filter: #{@filter}" if @filter
    info << "#{@marked.size} marked" unless @marked.empty?
    info << "#{@sel + 1}/#{@items.size}" unless @items.empty?
    right = info.empty? ? ' ' : " #{info.join('  ')} "
    out << C.move(2, 1) << C.style(:underline, :bold) <<
      fit(" #{@dir || 'Volumes & assigns'}", w - right.length) <<
      C.style(:underline) << right << C.style

    list_rows.times do |r|
      out << C.move(LIST_TOP + r, 1)
      item = @items[@top + r]
      out << (item ? item_line(item, @top + r == @sel, w) : C.clear_line)
    end
    if @items.none? { |i| i.path }
      out << C.move(LIST_TOP + 2, 3) << C.style(:italic) <<
        (@filter ? 'Nothing matches the filter.' : 'This directory is empty.') << C.style
    end

    out << C.move(@rows - 1, 1) << fit(" #{status_text}", w)
    out << C.move(@rows, 1) << key_bar(KEYS, w, KEYS_RIGHT) << PARK
    @msg = nil
    C.write(out)
  end

  # Where the (hidden) cursor waits after drawing: ViNCEd scrolls the
  # window to keep the cursor in view, so it must not stay at the edge
  PARK = C.move(1, 1)

  SLOGAN = 'Leave it to the Sarge!'

  def title_bar(w)
    left = ' Sergeant'
    right = "v#{SGT_VERSION} "
    middle = w - left.length - right.length
    slogan = middle >= SLOGAN.length + 4 ? "  #{SLOGAN}" : ''
    BAR_BOLD + left + BAR + fit(slogan, middle) + right + C.style
  end

  # Keys as little key caps on the bar: " Spc  mark   c  copy ...", with
  # the keys in right at the right end; keys that do not fit are left out
  def key_bar(keys, w, right = [])
    caps = lambda do |list, room|
      text = ''
      used = 0
      list.each do |k, t|
        len = k.length + t.length + 4
        break if used + len > room
        text << KEYCAP << " #{k} " << BAR << " #{t} "
        used += len
      end
      [text, used]
    end
    rtext, rused = caps.call(right, w - 1)
    ltext, lused = caps.call(keys, w - 1 - rused)
    BAR + ' ' + ltext + ' ' * (w - 1 - lused - rused) + rtext + C.style
  end

  def item_line(item, selected, w)
    mark = @marked[item.path] ? '*' : ' '
    right = if item.note then item.note
            elsif item.dir then '<dir>'
            elsif @show_sizes then human_size(item.size)
            else ''
            end
    name_w = w - right.length - 4
    label = item.path.nil? || !item.dir || !@dir ? item.name : "#{item.name}/"
    text = "#{mark} #{fit(label, name_w)} #{right} "
    attrs = []
    attrs << :bold if item.dir
    attrs << :underline if @marked[item.path]
    # the cursor bar: shine pen on the text pen (white on black on a
    # standard Workbench); directories in the shine pen, files in the text pen
    if selected
      C.style(*attrs, fg: 2, bg: 1) + text + C.style
    else
      C.style(*attrs, fg: item.dir ? 2 : 1) + text + C.style
    end
  end

  def status_text
    return @msg if @msg
    parts = []
    if @clip
      parts << "#{@clip[1].size} to #{@clip[0] == :copy ? 'copy' : 'move'} - p pastes here"
    end
    unless @marked.empty?
      parts << "marked: #{@marked.size}"
    end
    if current && !current.dir
      parts << "#{current.name}  #{current.size} bytes"
    end
    parts.empty? ? "#{@items.count { |i| i.path }} items" : parts.join('  |  ')
  end

  # Cut or pad a string to exactly w characters
  def fit(s, w)
    return '' if w <= 0
    s.length > w ? s[0, w - 1] + '~' : s.ljust(w)
  end

  # ------------------------------------------------------------ keys

  def handle(key)
    case key
    when :up, 'k' then @sel -= 1
    when :down, 'j' then @sel += 1
    when :shift_up then @sel -= list_rows - 1
    when :shift_down then @sel += list_rows - 1
    when 'g' then @sel = 0
    when 'G' then @sel = @items.size - 1
    when :enter, :right, 'l' then open_current
    when :left, 'h', :backspace then go_up
    when ' ' then toggle_mark
    when 'u' then @marked.clear
    when 'c' then clip(:copy)
    when 'x' then clip(:cut)
    when 'p' then paste
    when 'd', :delete then delete_targets
    when 'r' then rename_current
    when 'n' then new_item
    when 'f' then set_filter
    when 'v', '~' then goto(nil)
    when 's' then @show_sizes = !@show_sizes
    when 'S' then show_marked_size
    when 'i' then info
    when ':' then run_command
    when 'R' then refresh
    when 'm', '?', :help then help
    when :esc
      return false unless @filter
      @filter = nil
      load_items(current && current.name)
    when 'q' then return false
    end
    true
  end

  def goto(dir, keep = nil)
    @dir = dir
    @filter = nil
    load_items(keep)
  end

  def open_current
    item = current
    return unless item
    if item.path.nil?
      go_up
    elsif item.dir
      goto(item.path)
    else
      view_file(item.path)
    end
  end

  def go_up
    if @filter
      @filter = nil
      load_items(current && current.name)
    elsif @dir
      parent = AmigaPath.parent(@dir)
      if parent
        goto(parent, AmigaPath.basename(@dir))
      else
        goto(nil, @dir.chomp(':'))
      end
    end
  end

  def toggle_mark
    item = current
    return unless item && @dir && item.path
    if @marked[item.path]
      @marked.delete(item.path)
    else
      @marked[item.path] = true
    end
    @sel += 1
  end

  def clip(mode)
    paths = targets
    return @msg = 'Nothing to copy here' if paths.empty?
    @clip = [mode, paths]
    @marked.clear
    @msg = "#{paths.size} item(s) to #{mode == :copy ? 'copy' : 'move'}: go to the destination and press p"
  end

  def paste
    return @msg = 'Nothing to paste: mark files, then c or x' unless @clip
    return @msg = 'Open a directory to paste into' unless @dir
    mode, paths = @clip
    done = 0
    paths.each do |src|
      name = AmigaPath.basename(src)
      dst = AmigaPath.join(@dir, name)
      if File.directory?(src) && AmigaPath.inside?(@dir, src)
        @msg = "Can't put #{name} inside itself"
        next
      end
      if dst.downcase == src.downcase
        next if mode == :cut
        dst = free_name(@dir, name)
      elsif File.exist?(dst)
        case ask("#{name} exists here: (o)verwrite, (s)kip, (r)ename copy? ", %w[o s r])
        when 'o' then FileOps.delete(dst)
        when 'r' then dst = free_name(@dir, name)
        else next
        end
      end
      busy("#{mode == :copy ? 'Copying' : 'Moving'} #{name}...")
      begin
        mode == :copy ? FileOps.copy(src, dst) : FileOps.move(src, dst)
        done += 1
      rescue SystemCallError, IOError => e
        @msg = "#{name}: #{e.message}"
        break
      end
    end
    @clip = nil if mode == :cut
    load_items(current && current.name)
    @msg ||= "#{done} item(s) #{mode == :copy ? 'copied' : 'moved'}"
  end

  def free_name(dir, name)
    base = name
    ext = ''
    dot = name.rindex('.')
    if dot && dot > 0
      base = name[0...dot]
      ext = name[dot..-1]
    end
    n = 1
    loop do
      candidate = n == 1 ? "#{base}_copy#{ext}" : "#{base}_copy#{n}#{ext}"
      path = AmigaPath.join(dir, candidate)
      return path unless File.exist?(path)
      n += 1
    end
  end

  def delete_targets
    paths = targets
    return @msg = 'Nothing to delete' if paths.empty?
    what = paths.size == 1 ? AmigaPath.basename(paths[0]) : "#{paths.size} items"
    return @msg = 'Not deleted' unless ask("Delete #{what}? (y/n) ", %w[y n]) == 'y'
    done = 0
    paths.each do |path|
      busy("Deleting #{AmigaPath.basename(path)}...")
      begin
        FileOps.delete(path)
        @marked.delete(path)
        done += 1
      rescue SystemCallError, IOError => e
        @msg = "#{AmigaPath.basename(path)}: #{e.message} (protected or in use?)"
        break
      end
    end
    keep = @sel
    load_items
    @sel = keep
    @msg ||= "#{done} item(s) deleted"
  end

  def rename_current
    item = current
    return unless item && @dir && item.path
    name = prompt('New name: ', item.name)
    return if name.nil? || name.empty? || name == item.name
    return @msg = 'A name cannot contain : or /' if name.include?(':') || name.include?('/')
    begin
      File.rename(item.path, AmigaPath.join(@dir, name))
        load_items(name)
    rescue SystemCallError => e
      @msg = "Rename failed: #{e.message}"
    end
  end

  # n: an empty file or a directory
  def new_item
    return @msg = 'Open a directory first' unless @dir
    kind = ask('New (f)ile or (d)irectory? ', %w[f d], true)
    return if kind.nil?
    what = kind == 'f' ? 'file' : 'directory'
    name = prompt("New #{what}: ", '')
    return if name.nil? || name.empty?
    return @msg = 'A name cannot contain : or /' if name.include?(':') || name.include?('/')
    path = AmigaPath.join(@dir, name)
    return @msg = "#{name} already exists" if File.exist?(path)
    begin
      kind == 'f' ? File.open(path, 'w') {} : Dir.mkdir(path)
      load_items(name)
      @msg = "New #{what} #{name}"
    rescue SystemCallError => e
      @msg = "Can't create #{name}: #{e.message}"
    end
  end

  def set_filter
    f = prompt('Filter: ', @filter || '')
    @filter = f.nil? || f.empty? ? nil : f
    load_items
  end

  def refresh
    read_size
    load_items(current && current.name)
    @msg = "Window #{@rows} x #{@cols}"
  end

  def show_marked_size
    paths = targets
    return if paths.empty?
    busy('Counting...')
    @msg = "#{paths.size} item(s): #{human_size(FileOps.total(paths))} (#{FileOps.total(paths)} bytes)"
  end

  # An AmigaDOS command in the current directory, with its output shown
  def run_command
    cmd = prompt('Command: ', '')
    return if cmd.nil? || cmd.empty?
    C.write(C.show_cursor + C.clear)
    C.raw = false
    old = Dir.pwd
    begin
      Dir.chdir(@dir) if @dir
      system(cmd)
    ensure
      Dir.chdir(old)
    end
    print "\n-- press a key --"
    C.raw = true
    C.getkey
    C.write(C.clear)
    load_items(current && current.name)
  end

  # A text file, a page at a time
  def view_file(path)
    data = File.open(path, 'rb') { |f| f.read(64 * 1024) } || ''
    if data.count("\x00") > 0
      return @msg = 'Not a text file (try : and Type or MultiView)'
    end
    lines = data.split("\n").map { |l| l.delete("\r").gsub("\t", '    ') }
    top = 0
    page = @rows - 3
    loop do
      pos = " #{top + 1}-#{[top + page, lines.size].min} of #{lines.size} "
      out = C.clear + title_bar(@cols) + C.move(2, 1) + C.style(:underline, :bold) +
            fit(" #{path}", @cols - pos.length) + C.style(:underline) + pos + C.style
      lines[top, page].to_a.each_with_index do |l, i|
        out << C.move(i + 3, 1) << fit(" #{l.gsub(/[\x00-\x1f\x7f-\x9f]/, '.')}", @cols)
      end
      out << C.move(@rows, 1) << key_bar([%w[Up/Dn line], %w[Spc next], %w[b prev], %w[q close]], @cols) << PARK
      C.write(out)
      case C.getkey
      when :down, 'j' then top += 1
      when :up, 'k' then top -= 1
      when ' ', :shift_down then top += page - 1
      when 'b', :shift_up then top -= page - 1
      when 'q', :esc, :left, 'h', :backspace then break
      end
      top = [[top, lines.size - page].min, 0].max
    end
    C.write(C.clear)
  rescue SystemCallError, IOError => e
    @msg = "Can't read: #{e.message}"
  end

  # i: the disk this directory is on, and what the marked items (or the
  # one under the cursor) hold
  def info
    path = @dir || (current && current.path)
    return unless path
    busy('Counting...')
    disk = Disk.info(path)
    lines = []
    if disk
      bar_w = 20
      full = disk[:percent] * bar_w / 100
      lines << ['Disk', "#{disk[:name]} (#{disk[:device]})  #{disk[:state]}"]
      lines << ['Size', human_size(disk[:size])]
      lines << ['Used', "#{human_size(disk[:used])}  [#{'#' * full}#{'.' * (bar_w - full)}] #{disk[:percent]}%"]
      lines << ['Free', human_size(disk[:free])]
    else
      lines << ['Disk', "Info has no details about #{path}"]
    end
    paths = targets
    unless paths.empty?
      bytes, files, dirs = FileOps.stats(paths)
      what = if paths.size > 1 then "#{paths.size} marked items"
             else
               AmigaPath.basename(paths[0]) + (File.directory?(paths[0]) ? '/' : '')
             end
      folders = paths.count { |pth| File.directory?(pth) }
      dirs -= folders                     # not the items themselves
      lines << ['', '']
      lines << ['Item', what]
      lines << [folders > 0 ? 'Holds' : 'Size',
                bytes < 1024 ? "#{bytes} bytes" : "#{human_size(bytes)}  (#{bytes} bytes)"]
      lines << ['', "#{count(files, 'file')}, #{count(dirs, 'directory', 'directories')} inside"] if folders > 0
      if disk && disk[:used] > 0
        share = bytes * 100 / disk[:used]
        lines << ['', "#{share > 0 ? share : '<1'}% of the used space"]
      end
    end
    out = C.clear + title_bar(@cols) + C.move(2, 1) + C.style(:underline, :bold) +
          fit(" Info - #{path}", @cols) + C.style
    lines.each_with_index do |(k, t), i|
      break if i + 4 > @rows - 1
      out << C.move(i + 4, 3) << C.style(:bold) << k.ljust(8) << C.style << fit(t, @cols - 11)
    end
    out << C.move(@rows, 1) << key_bar([['any key', 'back']], @cols) << PARK
    C.write(out)
    C.getkey
    C.write(C.clear)
  end

  # count(3, 'file') -> "3 files"
  def count(n, one, many = "#{one}s")
    "#{n} #{n == 1 ? one : many}"
  end

  def help
    keys = [
      ['Up/Down  k/j', 'move'],
      ['Shift+Up/Down', 'a page up/down'],
      ['g / G', 'first / last'],
      ['Enter  Right  l', 'open directory, view text file'],
      ['Left  h  Backspace', 'up one directory'],
      ['v  ~', 'volumes and assigns'],
      ['Space', 'mark / unmark, u unmarks all'],
      ['c / x', 'copy / cut marked (or current)'],
      ['p', 'paste here'],
      ['d  Del', 'delete marked (or current)'],
      ['r', 'rename'],
      ['n', 'new file or directory'],
      ['f', 'filter this directory'],
      ['s / S', 'sizes on/off / size of marked'],
      ['i', 'disk space, size of marked'],
      [':', 'run an AmigaDOS command here'],
      ['R', 'reread directory and window size'],
      ['q  Esc', 'quit (Esc clears a filter first)']
    ]
    out = C.clear + title_bar(@cols) + C.move(2, 1) + C.style(:underline, :bold) +
          fit(' Keys - Sergeant for AmigaOS', @cols) + C.style
    keys.each_with_index do |(k, t), i|
      break if i + 4 > @rows - 1
      out << C.move(i + 4, 3) << C.style(:bold) << k.ljust(20) << C.style << fit(t, @cols - 23)
    end
    out << C.move(@rows, 1) << key_bar([['any key', 'back']], @cols) << PARK
    C.write(out)
    C.getkey
    C.write(C.clear)
  end

  # ------------------------------------------------------------ input line

  def busy(text)
    C.write(C.move(@rows - 1, 1) + C.style(:bold) + fit(" #{text}", @cols) + C.style + PARK)
  end

  # A question answered with one of the given keys; Esc answers the last
  # one (n, skip), or nil when esc_nil is set
  def ask(question, answers, esc_nil = false)
    C.write(C.move(@rows - 1, 1) + C.style(:bold) + fit(" #{question}", @cols) + C.style + PARK)
    loop do
      k = C.getkey
      return (esc_nil ? nil : answers.last) if k == :esc
      return k.downcase if k.is_a?(String) && answers.include?(k.downcase)
    end
  end

  # One line of text on the status line; nil when cancelled with Esc
  def prompt(label, text)
    label = " #{label}"
    text = text.dup
    loop do
      w = @cols - label.length - 1
      shown = text.length > w ? text[-w..-1] : text
      C.write(C.move(@rows - 1, 1) + C.style(:bold) + label + C.style + fit(shown, w) +
              C.move(@rows - 1, label.length + shown.length + 1) + C.show_cursor)
      k = C.getkey
      case k
      when :enter then break
      when :esc then text = nil; break
      when :backspace then text = text[0...-1]
      when String then text << k if k.ord >= 32
      end
    end
    C.write(C.hide_cursor)
    text
  end
end

# ---------------------------------------------------------------- start

unless C.interactive?
  puts 'sgt needs a Shell window'
  exit 1
end

arg = ARGV[0].to_s.strip
start = arg.empty? ? Dir.pwd : AmigaPath.clean(arg)
unless File.directory?(start)
  puts "sgt: #{start} is not a directory"
  exit 1
end
last = Sergeant.new(start).run
puts last if last
