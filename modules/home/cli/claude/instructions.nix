# Global rules and skills.
# Skills only keep their frontmatter description in context until invoked;
# rules are loaded in full every session. Put situational guidance in skills,
# not in rules.
{
  lib,
  config,
  ...
}:
let
  cfg = config.claude;
  without = names: lib.filterAttrs (name: _: !(lib.elem name names));
in
{
  options.claude = {
    adminByRequest.enable = lib.mkEnableOption "the admin-by-request rule and skill, for machines that run the Admin By Request privilege manager (the work laptop)";

    esetAntivirus.enable = lib.mkEnableOption "the eset-antivirus-diagnosis skill, for machines that run ESET Endpoint Antivirus (the work laptop)";

    excludeRules = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      example = [ "caveman-by-default" ];
      description = "Names of this module's default rules to leave out on this host.";
    };

    excludeSkills = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      example = [ "oracle-cloud" ];
      description = "Names of this module's default skills to leave out on this host.";
    };
  };

  config = lib.mkIf cfg.enable {
    programs.claude-code = {
      skills = without cfg.excludeSkills (
        {
          google-dev-style = ./claude_code_skills/google-dev-style.md;
          runbook-writing-style = ./claude_code_skills/runbook-writing-style.md;
          oracle-cloud = ./claude_code_skills/oracle-cloud.md;
          skill-selection-guide = ./claude_code_skills/skill-selection-guide.md;
          personal-setup = ./claude_code_skills/personal-setup.md;
          new-website = ./claude_code_skills/new-website.md;
        }
        # Global, not a project skill: it must reach sessions in any
        # directory, and survive a reinstall of the work laptop.
        // lib.optionalAttrs cfg.adminByRequest.enable {
          admin-by-request = ./claude_code_skills/admin-by-request.md;
        }
        # Same reason: ESET quarantines files in any directory, not only here.
        // lib.optionalAttrs cfg.esetAntivirus.enable {
          eset-antivirus-diagnosis = ./claude_code_skills/eset-antivirus-diagnosis.md;
        }
      );

      rules = without cfg.excludeRules (
        {
          aws-agent-rules = ./claude_code_rules/aws-agent-rules.md;
          no-em-dashes = ./claude_code_rules/no-em-dashes.md;
          no-latin-abbreviations = ./claude_code_rules/no-latin-abbreviations.md;
          caveman-by-default = ./claude_code_rules/caveman-by-default.md;
          # One sentence per line in multi-line code comments: easier to read
          # and to diff than comments wrapped at a fixed width.
          comment-line-breaks = ./claude_code_rules/comment-line-breaks.md;
          git-accounts = ./claude_code_rules/git-accounts.md;
          web-verification = ./claude_code_rules/web-verification.md;
          # Turns "go deeper" requests into a sharper task instead of a
          # bigger one: expert view, raw material, methods, external check.
          deeper-not-bigger = ./claude_code_rules/deeper-not-bigger.md;
          # Bash tool traps (hung TUIs, orphaned processes, pkill killing
          # its own shell) learned the hard way; shared by every host.
          shell-hygiene = ./claude_code_rules/shell-hygiene.md;
          # Each repo's CLAUDE.md keeps a "Traps and practices" section that
          # every session grows on its own, so a lesson is learned once.
          repo-traps = ./claude_code_rules/repo-traps.md;
          # The user does not read specs or plans: an agent reviews them
          # against the code, and the user only gets the decisions.
          agent-reviews-specs = ./claude_code_rules/agent-reviews-specs.md;
          # Most context goes to what a session reads, not to the setup: a
          # session once burned 180k tokens dumping whole files.
          context-economy = ./claude_code_rules/context-economy.md;
          # Tests, builds, searches and mechanical edits go to Haiku: cheaper,
          # and their output stays out of the main context.
          haiku-delegation = ./claude_code_rules/haiku-delegation.md;
          # Short on purpose: points every session at nixos-config and
          # krappvim; the detail lives in the personal-setup skill.
          personal-setup = ./claude_code_rules/personal-setup.md;
        }
        # Short pointer that makes every session load the admin-by-request
        # skill before touching sudo, nsswitch, PAM or ABR itself: a skill
        # description alone was not enough to stop a session from stopping
        # abr-service, which broke sudo.
        // lib.optionalAttrs cfg.adminByRequest.enable {
          admin-by-request = ./claude_code_rules/admin-by-request.md;
        }
      );
    };
  };
}
