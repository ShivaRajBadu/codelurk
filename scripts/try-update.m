// Loaded into the real app by try-update.sh, so that it can be tried out without a person. It takes orders from a file, writes
// down what can be seen, and makes sure that no window leaves the first desktop or comes to the front. Never part of what we publish.
#import <AppKit/AppKit.h>
#import <dlfcn.h>
#import <fcntl.h>
#import <objc/runtime.h>

static NSString *folder;
static char crashed[PATH_MAX];

static void each(NSView *v, void (^f)(NSView *)) {
  if (v.isHidden) return;
  f(v);
  for (NSView *s in v.subviews.copy) each(s, f);
}
static void everywhere(void (^f)(NSView *)) {
  for (NSWindow *w in NSApp.windows) if (w.isVisible) each(w.contentView.superview ?: w.contentView, f);
}
static NSMenuItem *item(NSMenu *m, NSString *title) {
  [m update];
  for (NSMenuItem *i in m.itemArray) {
    if ([i.title isEqual:title]) return i;
    NSMenuItem *inside = i.submenu ? item(i.submenu, title) : nil;
    if (inside) return inside;
  }
  return nil;
}

/// "see", "quit", "click <button>", or "menu <item>".
static NSString *obey(NSString *order) {
  NSRange gap = [order rangeOfString:@" "];
  NSString *what = gap.length ? [order substringToIndex:gap.location] : order, *title = gap.length ? [order substringFromIndex:gap.location + 1] : @"";
  if ([what isEqual:@"quit"]) { dispatch_async(dispatch_get_main_queue(), ^{ [NSApp terminate:nil]; }); return @"quitting"; }
  if ([what isEqual:@"click"]) {
    __block NSButton *button = nil;
    everywhere(^(NSView *v) { if ([v isKindOfClass:NSButton.class] && [((NSButton *)v).title isEqual:title]) button = (NSButton *)v; });
    if (!button) return @"no such button";
    dispatch_async(dispatch_get_main_queue(), ^{ [button performClick:nil]; });
    return @"clicked";
  }
  if ([what isEqual:@"menu"]) {
    NSMenuItem *i = item(NSApp.mainMenu, title);
    if (!i.isEnabled) return i ? @"it is off" : @"no such item";
    [i.menu performActionForItemAtIndex:[i.menu indexOfItem:i]];
    return @"chosen";
  }
  NSMutableArray *all = [NSMutableArray arrayWithObject:[NSString stringWithFormat:@"version %@", NSBundle.mainBundle.infoDictionary[@"CFBundleShortVersionString"]]];
  everywhere(^(NSView *v) {
    NSString *s = [v isKindOfClass:NSButton.class] ? [NSString stringWithFormat:@"[%@]", ((NSButton *)v).title] : [v isKindOfClass:NSTextField.class] ? ((NSTextField *)v).stringValue : @"";
    if (s.length > 2) [all addObject:s];
  });
  return [all componentsJoinedByString:@"\n"];
}

static BOOL stayOnFirstDesktop(void) {
  void *sky = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY);
  uint32_t (*main)(void) = dlsym(sky, "SLSMainConnectionID");
  CFArrayRef (*spaces)(uint32_t) = dlsym(sky, "SLSCopyManagedDisplaySpaces");
  int32_t (*assign)(uint32_t, pid_t, uint64_t) = dlsym(sky, "SLSProcessAssignToSpace");
  if (!main || !spaces || !assign) return NO;
  for (NSDictionary *space in ((NSArray *)CFBridgingRelease(spaces(main()))).firstObject[@"Spaces"])
    if ([space[@"type"] intValue] == 0) return assign(main(), getpid(), [space[@"id64"] unsignedLongLongValue]) == 0;
  return NO;
}

// Ends it at once when it crashes, and leaves a note. Otherwise macOS would put its report in front of whoever works here.
static void end(int reason) {
  close(open(crashed, O_CREAT | O_WRONLY, 0600));
  kill(getpid(), SIGKILL);
}
static void endForException(NSException *e) {
  fprintf(stderr, "%s\n", e.description.UTF8String);
  end(0);
}

// The app comes to the front when it starts. If asking for that doesn't help, it asks the system to do it.
static void stayBehind(id self, SEL _cmd, BOOL ignoringOthers) {}
static void openNothing(id self, SEL _cmd, NSURL *app, id how, id then) {}
static void replace(Class c, SEL name, IMP with) {
  Method m = class_getInstanceMethod(c, name);
  if (m) method_setImplementation(m, with);
}
// It opens itself again with a command.
static void (*setArguments)(id, SEL, NSArray *);
static void openBehind(id self, SEL _cmd, NSArray *all) {
  NSMutableArray *out = [NSMutableArray array];
  for (NSString *a in all) [out addObject:[a stringByReplacingOccurrencesOfString:@"/usr/bin/open " withString:@"/usr/bin/open -g "]];
  setArguments(self, _cmd, out);
}
// Settings of its own, for a copy that goes by the real name.
static NSUserDefaults *ownSettings(id self, SEL _cmd) {
  static NSUserDefaults *own;
  static dispatch_once_t once;
  dispatch_once(&once, ^{ own = [[NSUserDefaults alloc] initWithSuiteName:@(getenv("TRY_SETTINGS"))]; });
  return own;
}

__attribute__((constructor)) static void begin(void) {
  if (!getenv("TRY_FOLDER")) return;
  folder = @(getenv("TRY_FOLDER"));
  strlcpy(crashed, [folder stringByAppendingPathComponent:@"crashed"].fileSystemRepresentation, sizeof crashed);
  for (NSNumber *s in @[@SIGABRT, @SIGSEGV, @SIGBUS, @SIGILL, @SIGTRAP, @SIGFPE, @SIGSYS]) signal(s.intValue, end);
  if (!stayOnFirstDesktop()) { fprintf(stderr, "Its windows can't be kept on the first desktop.\n"); exit(9); }
  replace(NSWorkspace.class, @selector(openApplicationAtURL:configuration:completionHandler:), (IMP)openNothing);
  replace(NSApplication.class, @selector(activateIgnoringOtherApps:), (IMP)stayBehind);
  replace(NSApplication.class, NSSelectorFromString(@"activate"), (IMP)stayBehind);
  if (getenv("TRY_SETTINGS")) method_setImplementation(class_getClassMethod(NSUserDefaults.class, @selector(standardUserDefaults)), (IMP)ownSettings);
  Method set = class_getInstanceMethod([[NSTask new] class], @selector(setArguments:));
  setArguments = (void *)method_getImplementation(set);
  method_setImplementation(set, (IMP)openBehind);
  NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
  // AppKit sets its own handler for exceptions on the way.
  [center addObserverForName:NSApplicationWillFinishLaunchingNotification object:nil queue:nil usingBlock:^(NSNotification *n) { NSSetUncaughtExceptionHandler(endForException); }];
  // What it opens gets the same environment. So this says which version is meant.
  if (getenv("TRY_CRASH") && [NSBundle.mainBundle.infoDictionary[@"CFBundleShortVersionString"] isEqual:@(getenv("TRY_CRASH"))]) [center addObserverForName:NSApplicationDidFinishLaunchingNotification object:nil queue:nil usingBlock:^(NSNotification *n) { abort(); }];
  [center addObserverForName:NSApplicationDidBecomeActiveNotification object:nil queue:nil usingBlock:^(NSNotification *n) { [@"" writeToFile:[folder stringByAppendingPathComponent:@"front"] atomically:YES encoding:NSUTF8StringEncoding error:nil]; }];

  static dispatch_source_t timer;
  timer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_main_queue());
  dispatch_source_set_timer(timer, DISPATCH_TIME_NOW, NSEC_PER_SEC / 20, NSEC_PER_SEC / 50);
  dispatch_source_set_event_handler(timer, ^{
    NSString *file = [folder stringByAppendingPathComponent:@"order"], *order = [NSString stringWithContentsOfFile:file encoding:NSUTF8StringEncoding error:nil];
    if (!order) return;
    [NSFileManager.defaultManager removeItemAtPath:file error:nil];
    [obey([order stringByTrimmingCharactersInSet:NSCharacterSet.newlineCharacterSet]) writeToFile:[folder stringByAppendingPathComponent:@"answer"] atomically:YES encoding:NSUTF8StringEncoding error:nil];
  });
  dispatch_resume(timer);
}
