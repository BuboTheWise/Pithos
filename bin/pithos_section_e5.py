    elif args.command == "e5":
        print("Pithos Phase E5: Runtime memory limits + budget verification")
        try:
            from pithos_e5_checks import run_e5_dry_run, run_e5_apply, run_e5_check
        except ImportError as e:
            print(f"[ERROR] Failed to import pithos_e5_checks: {e}")
            sys.exit(EXIT_PLATFORM_ERROR)
        # Handle flags
        check = getattr(args, "check", False)
        apply = getattr(args, "apply", False)
        dry_run = getattr(args, "dry_run", False)
        if dry_run:
            result = run_e5_dry_run(args)
            sys.exit(result)
        elif apply:
            result = run_e5_apply(args)
            sys.exit(result)
        elif check:
            result = run_e5_check(args)
            sys.exit(result)
        else:
            result = run_e5_check(args)
            sys.exit(result)
