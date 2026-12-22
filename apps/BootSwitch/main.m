/* Boot Switch: where the phone starts next. The work is hakios-bootd's (hakios components/bootswitch), asked over its socket. */
#import <UIKit/UIKit.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <unistd.h>

#define SOCKET_PATH "/private/var/run/hakios-bootd.sock"

/* nil when the phone is going down, else what went wrong */
static NSString *
ask(NSString *word)
{
	struct sockaddr_un address = { .sun_family = AF_UNIX, .sun_path = SOCKET_PATH };
	struct timeval limit = { .tv_sec = 4 };
	NSString *line = [word stringByAppendingString:@"\n"];
	char answer[200] = "";
	int fd = socket(AF_UNIX, SOCK_STREAM, 0), one = 1;
	ssize_t n;

	if (fd < 0) {
		return @(strerror(errno));
	}
	setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, sizeof(one));
	setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &limit, sizeof(limit));
	if (connect(fd, (struct sockaddr *)&address, sizeof(address)) != 0) {
		NSString *why = [NSString stringWithFormat:@"The helper (hakios-bootd) does not answer: %s", strerror(errno)];

		close(fd);
		return why;
	}
	(void)write(fd, line.UTF8String, strlen(line.UTF8String));
	n = read(fd, answer, sizeof(answer) - 1);
	close(fd);
	if (n <= 0) {
		return @"The helper (hakios-bootd) gave no answer.";
	}
	return strcmp(answer, "ok") == 0 ? nil : @(answer);
}

@interface BootSwitchController : UITableViewController
@end

@implementation BootSwitchController {
	NSArray<NSArray<NSDictionary *> *> *_sections;
}

- (instancetype)init
{
	if ((self = [super initWithStyle:UITableViewStyleInsetGrouped]) != nil) {
		_sections = @[
			@[
				@{ @"word": @"restart", @"title": @"Restart iOS", @"symbol": @"arrow.clockwise", @"color": UIColor.systemBlueColor,
				   @"text": @"iOS starts again." },
			],
			@[
				@{ @"word": @"android", @"title": @"Android", @"symbol": @"arrow.left.arrow.right", @"color": UIColor.systemGreenColor,
				   @"text": @"Android becomes what this phone starts, until you switch back: in Android with the KernelSU module, or with a "
				             "computer (fastboot set_active a)." },
				@{ @"word": @"recovery", @"title": @"Android's Recovery", @"symbol": @"cross.case", @"color": UIColor.systemOrangeColor,
				   @"text": @"Not tried much: it may be Android itself that starts. Do not use Factory reset there: it erases Android's "
				             "data. Android becomes what this phone starts, until you switch back." },
			],
			@[
				@{ @"word": @"bootloader", @"title": @"Bootloader", @"symbol": @"cable.connector", @"color": UIColor.systemGrayColor,
				   @"text": @"For fastboot and a computer. \"Start\" there starts iOS again." },
			],
		];
	}
	return self;
}

- (void)viewDidLoad
{
	[super viewDidLoad];
	self.title = @"Boot Switch";
	self.navigationController.navigationBar.prefersLargeTitles = YES;
	[self.tableView registerClass:UITableViewCell.class forCellReuseIdentifier:@"cell"];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView
{
	return (NSInteger)_sections.count;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section
{
	return (NSInteger)_sections[(NSUInteger)section].count;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section
{
	return @[ @"This system", @"The other slot", @"Tools" ][(NSUInteger)section];
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)path
{
	UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"cell" forIndexPath:path];
	NSDictionary *row = _sections[(NSUInteger)path.section][(NSUInteger)path.row];
	UIListContentConfiguration *content = [UIListContentConfiguration cellConfiguration];

	content.text = row[@"title"];
	content.image = [UIImage systemImageNamed:row[@"symbol"]];
	content.imageProperties.tintColor = row[@"color"];
	cell.contentConfiguration = content;
	cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
	return cell;
}

- (void)tell:(NSString *)title text:(NSString *)text
{
	UIAlertController *alert = [UIAlertController alertControllerWithTitle:title message:text preferredStyle:UIAlertControllerStyleAlert];

	[alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
	[self presentViewController:alert animated:YES completion:nil];
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)path
{
	NSDictionary *row = _sections[(NSUInteger)path.section][(NSUInteger)path.row];
	UIAlertController *alert = [UIAlertController alertControllerWithTitle:row[@"title"] message:row[@"text"]
	    preferredStyle:UIAlertControllerStyleAlert];

	[tableView deselectRowAtIndexPath:path animated:YES];
	[alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
	[alert addAction:[UIAlertAction actionWithTitle:@"Restart" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
		self.view.userInteractionEnabled = NO;
		self.title = @"Restarting…";
		dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
			NSString *why = ask(row[@"word"]);

			dispatch_async(dispatch_get_main_queue(), ^{
				if (why != nil) {
					self.view.userInteractionEnabled = YES;
					self.title = @"Boot Switch";
					[self tell:@"Not restarted" text:why];
				}
			});
		});
	}]];
	[self presentViewController:alert animated:YES completion:nil];
}

@end

/* An application made with the iOS 27 SDK has to use scenes (Info.plist UIApplicationSceneManifest names this class). */
@interface SceneDelegate : UIResponder <UIWindowSceneDelegate>
@property (nonatomic, strong) UIWindow *window;
@end

@implementation SceneDelegate

- (void)scene:(UIScene *)scene willConnectToSession:(UISceneSession *)session options:(UISceneConnectionOptions *)options
{
	if (![scene isKindOfClass:UIWindowScene.class]) {
		return;
	}
	self.window = [[UIWindow alloc] initWithWindowScene:(UIWindowScene *)scene];
	self.window.rootViewController = [[UINavigationController alloc] initWithRootViewController:[BootSwitchController new]];
	[self.window makeKeyAndVisible];
}

@end

@interface AppDelegate : UIResponder <UIApplicationDelegate>
@end

@implementation AppDelegate
@end

int
main(int argc, char *argv[])
{
	@autoreleasepool {
		return UIApplicationMain(argc, argv, nil, NSStringFromClass(AppDelegate.class));
	}
}
