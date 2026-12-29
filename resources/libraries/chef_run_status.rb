module RbCommon
  #
  # Result of the last chef-client run of this node, kept in the node itself
  # (normal attribute redborder.chef_client) so the webui can show it (Monitor >
  # Chef). The Chef server only keeps ohai_time, the start of the last run that
  # saved the node: it says nothing of the runs that failed.
  #
  # Every cookbook of a redborder node type depends on rb-common, so this library
  # is loaded by every chef-client run, while the run context exists: the handler
  # is registered for that run only.
  #
  # - converge_complete: before the final save of the node, so a good run costs
  #   no extra request.
  # - run_failed: the node in memory may be half built (it is not saved on a
  #   failure), so the node is loaded again from the Chef server and only the
  #   result is added to it.
  #
  # Nothing here may break a run: every error is logged and swallowed.
  #
  module ChefRunStatus
    ATTRIBUTE = 'chef_client'.freeze
    MAX_ERROR = 1000

    module_function

    def register
      return if skip?

      # ohai_time: when this run read the system, at its very start
      start = Time.at(Chef.run_context.node['ohai_time'].to_f)
      start = Time.now if start.to_i.zero?
      failed_resource = nil
      updated = 0
      Chef.event_handler do
        on :resource_updated do |_resource, _action|
          updated += 1
        end

        on :resource_failed do |resource, _action, _exception|
          failed_resource ||= RbCommon::ChefRunStatus.describe(resource)
        end

        on :converge_complete do
          RbCommon::ChefRunStatus.save_success(Chef.run_context&.node, start, updated)
        end

        on :run_failed do |exception, run_status|
          node = run_status&.node || Chef.run_context&.node
          RbCommon::ChefRunStatus.save_failure(node, start, updated, exception, failed_resource)
        end
      end
    rescue StandardError => e
      Chef::Log.warn("rb-common: cannot register the chef-client run status handler: #{e.class}: #{e.message}")
    end

    def skip?
      Chef::Config[:solo_legacy_mode] || Chef::Config[:local_mode] || Chef::Config[:why_run] ||
        Chef.run_context.nil? || Chef.run_context.events.nil?
    end

    def describe(resource)
      # /var/chef/cache/cookbooks/rb-manager/recipes/configure.rb:19:in `from_file'
      line = resource.source_line.to_s.split('/cookbooks/').last.to_s.sub(/:in .*\z/, '')
      line.empty? ? resource.to_s : "#{resource} (#{line})"
    rescue StandardError
      resource.to_s
    end

    def save_success(node, start, updated)
      return unless node

      now = Time.now
      node.normal['redborder'][ATTRIBUTE] = result(start, now, true, updated).merge(
        'last_success' => now.to_i, 'failures' => 0
      )
    rescue StandardError => e
      Chef::Log.warn("rb-common: cannot keep the chef-client run status: #{e.class}: #{e.message}")
    end

    def save_failure(node, start, updated, exception, failed_resource)
      return unless node

      fresh = Chef::Node.load(node.name)
      previous = (fresh['redborder'] || {})[ATTRIBUTE] || {}
      fresh.normal['redborder'][ATTRIBUTE] = result(start, Time.now, false, updated).merge(
        'error' => error(exception), 'resource' => failed_resource,
        'last_success' => previous['last_success'], 'failures' => previous['failures'].to_i + 1
      )
      fresh.save
    rescue StandardError => e
      Chef::Log.warn("rb-common: cannot save the chef-client run status: #{e.class}: #{e.message}")
    end

    def result(start, finish, success, updated)
      {
        'start' => start.to_i, 'end' => finish.to_i, 'elapsed' => (finish - start).round(1),
        'success' => success, 'updated' => updated, 'version' => Chef::VERSION
      }
    end

    def error(exception)
      return unless exception

      # Chef wraps the error of a resource in the ones of its parents ("x had an error:
      # y had an error: Errno::EPERM: ..."): the resource is kept apart, only the cause here
      message = "#{exception.class}: #{exception.message}".split(' had an error: ').last
      message.strip[0, MAX_ERROR]
    end
  end
end

RbCommon::ChefRunStatus.register
