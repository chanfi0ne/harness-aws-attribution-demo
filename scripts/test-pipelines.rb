#!/usr/bin/env ruby
# Local structural checks, not a substitute for importing into Harness.
require "yaml"

root = File.expand_path("..", __dir__)
pipelines = %w[01-before.yaml 02-after.yaml].map do |file|
  YAML.load_file(File.join(root, "harness/pipelines", file)).fetch("pipeline")
end

pipelines.each_with_index do |pipeline, index|
  steps = pipeline.fetch("stages").first.fetch("stage").fetch("spec")
                  .fetch("execution").fetch("steps").map { |entry| entry.fetch("step") }
  raise "Expected apply/destroy lifecycle" unless steps.map { |s| s.fetch("type") } == %w[TerraformApply TerraformDestroy]
  specs = steps.map { |step| step.fetch("spec") }
  raise "State identifiers differ" unless specs.map { |s| s.fetch("provisionerIdentifier") }.uniq.size == 1
  raise "Delegate selectors differ" unless specs.map { |s| s.fetch("delegateSelectors") }.uniq.size == 1
  configs = specs.map { |spec| spec.fetch("configuration") }
  raise "Destroy must use the same explicit config and attribution" unless configs.first == configs.last
  raise "Expected inline configuration" unless configs.first.fetch("type") == "Inline"
  env = configs.first.fetch("spec").fetch("environmentVariables").to_h { |v| [v.fetch("name"), v.fetch("value")] }
  expected_user = index.zero? ? "harness-session" : "<+pipeline.triggeredBy.email>"
  raise "Wrong principal" unless env.fetch("TF_VAR_harness_user") == expected_user
  raise "Wrong source identity toggle" unless env.fetch("TF_VAR_set_source_identity") == (index.zero? ? "false" : "true")
  raise "Missing execution correlation" unless env.fetch("TF_VAR_harness_execution_id") == "<+pipeline.executionId>"
  raise "Missing role" unless env.fetch("TF_VAR_demo_role_arn") == "<+pipeline.variables.demo_role_arn>"
  raise "Missing region" unless env.fetch("TF_VAR_region") == "<+pipeline.variables.region>"
end

ids = pipelines.map { |p| p.fetch("stages").first.fetch("stage").fetch("spec").fetch("execution").fetch("steps").first.fetch("step").fetch("spec").fetch("provisionerIdentifier") }
raise "Pipelines must not share state" unless ids.uniq.size == 2
puts "Both pipelines pass lifecycle, state isolation, and attribution checks."
