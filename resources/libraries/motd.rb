module RbCommon
  # Helpers shared by the motd templates of every redborder node type
  module Motd
    DOCS_URL = 'https://docs.redborder.com'.freeze

    # redborder logo, 16 columns x 8 rows, drawn with half blocks and 256-color ANSI codes
    LOGO = [
      "   \e[38;5;196m▄▄██████▄▄\e[0m   ",
      " \e[38;5;196m▄██\e[0m\e[38;5;196;48;5;231m▀▀▀\e[0m\e[38;5;196m███████▄\e[0m ",
      "\e[38;5;196m▄██\e[0m\e[38;5;231m█████\e[0m\e[38;5;196;48;5;236m▀▀\e[0m\e[38;5;196m█████▄\e[0m",
      "\e[38;5;196m███\e[0m\e[38;5;231;48;5;196m▀\e[0m\e[38;5;231m███\e[0m\e[38;5;231;48;5;236m▀\e[0m\e[38;5;236m███\e[0m\e[38;5;196m█████\e[0m",
      "\e[38;5;196m████\e[0m\e[38;5;196;48;5;231m▀\e[0m\e[38;5;236;48;5;231m▀▀\e[0m\e[38;5;236m████\e[0m\e[38;5;196m█████\e[0m",
      "\e[38;5;196m▀███\e[0m\e[38;5;231;48;5;196m▀\e[0m\e[38;5;231m██\e[0m\e[38;5;236;48;5;196m▀▀▀\e[0m\e[38;5;196m█████▀\e[0m",
      " \e[38;5;196m▀████████████▀\e[0m ",
      "   \e[38;5;196m▀▀██████▀▀\e[0m   ",
    ].freeze
    LOGO_WIDTH = 16

    # Column where the values of the "  Label:   value" lines start
    VALUE_COLUMN = 19
    # Total width the wrapped lists must not exceed
    MAX_WIDTH = 100

    # Header lines common to every node: welcome, kernel, rpm versions and docs link
    def self.header(welcome, node, extra_versions = {})
      lines = [welcome]
      lines << "Kernel: #{node['os_version']}" if node['os_version']
      lines << ''
      rpms = node['redborder'] && node['redborder']['rpms']
      (rpms || {}).each do |k, v|
        lines << "  * #{format('redborder-%-12s', k)} => #{v}"
      end
      extra_versions.each do |k, v|
        lines << "  * #{format('%-22s', k)} => #{v}"
      end
      lines << ''
      lines << DOCS_URL
      lines
    end

    # Puts the logo on the left of the given text lines
    def self.with_logo(lines)
      rows = [LOGO.size, lines.size].max
      Array.new(rows) do |i|
        "  #{LOGO[i] || ' ' * LOGO_WIDTH}  #{lines[i]}".rstrip
      end.join("\n")
    end

    # Sorted, comma separated list split in lines aligned under the value column
    def self.wrap(list)
      width = MAX_WIDTH - VALUE_COLUMN
      lines = [String.new]
      list = list.sort
      list.each_with_index do |item, i|
        item = "#{item}, " if i < list.size - 1
        lines << String.new if !lines.last.empty? && (lines.last + item).rstrip.size > width
        lines.last << item
      end
      lines.map(&:rstrip).join("\n" + ' ' * VALUE_COLUMN)
    end
  end
end
