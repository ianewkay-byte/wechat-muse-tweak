#import <UIKit/UIKit.h>
#import <objc/message.h>
#import <WebKit/WebKit.h>
#import <PhotosUI/PhotosUI.h>

static NSString *const kMuseSettingsChanged = @"MuseSettingsChanged";

#pragma mark - Settings

@interface MuseSettings : NSObject
@property (nonatomic, assign) NSInteger iconType; // 0 sparkles, 1 emoji, 2 image
@property (nonatomic, copy) NSString *emoji;
@property (nonatomic, assign) NSInteger shape; // 0 circle, 1 rounded, 2 square
@property (nonatomic, assign) CGFloat iconSize; // 44...72
+ (instancetype)shared;
- (void)save;
- (NSString *)imagePath;
- (UIImage *)customImage;
- (void)saveImage:(UIImage *)image;
- (void)resetAll;
@end

@implementation MuseSettings

+ (instancetype)shared {
    static MuseSettings *instance;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[MuseSettings alloc] init];
        [instance load];
    });
    return instance;
}

- (void)load {
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    self.iconType = [defaults integerForKey:@"MuseIconType"];
    self.emoji = [defaults stringForKey:@"MuseIconEmoji"];
    if (self.emoji.length == 0) {
        self.emoji = @"✨";
    }
    self.shape = [defaults integerForKey:@"MuseIconShape"];
    self.iconSize = [defaults doubleForKey:@"MuseIconSize"];
    if (self.iconSize < 40.0) {
        self.iconSize = 56.0;
    }
}

- (void)save {
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    [defaults setInteger:self.iconType forKey:@"MuseIconType"];
    [defaults setObject:self.emoji forKey:@"MuseIconEmoji"];
    [defaults setInteger:self.shape forKey:@"MuseIconShape"];
    [defaults setDouble:self.iconSize forKey:@"MuseIconSize"];
    [defaults synchronize];
    [[NSNotificationCenter defaultCenter] postNotificationName:kMuseSettingsChanged object:nil];
}

- (NSString *)imagePath {
    NSString *library = [NSSearchPathForDirectoriesInDomains(NSLibraryDirectory, NSUserDomainMask, YES) firstObject];
    NSString *dir = [library stringByAppendingPathComponent:@"MusePlugin"];
    [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
    return [dir stringByAppendingPathComponent:@"icon.png"];
}

- (UIImage *)customImage {
    return [UIImage imageWithContentsOfFile:[self imagePath]];
}

- (void)saveImage:(UIImage *)image {
    if (!image) {
        [[NSFileManager defaultManager] removeItemAtPath:[self imagePath] error:nil];
        return;
    }
    CGFloat maxSide = 300.0;
    CGFloat scale = MIN(1.0, maxSide / MAX(image.size.width, image.size.height));
    CGSize target = CGSizeMake(image.size.width * scale, image.size.height * scale);
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:target];
    UIImage *scaled = [renderer imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        [image drawInRect:CGRectMake(0, 0, target.width, target.height)];
    }];
    NSData *data = UIImagePNGRepresentation(scaled);
    [data writeToFile:[self imagePath] atomically:YES];
}

- (void)resetAll {
    self.iconType = 0;
    self.emoji = @"✨";
    self.shape = 0;
    self.iconSize = 56.0;
    [self saveImage:nil];
    [self save];
}

@end

static UIImage *MuseEmojiImage(NSString *text, CGFloat size) {
    if (text.length == 0) {
        text = @"✨";
    }
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(size, size)];
    return [renderer imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        NSMutableParagraphStyle *style = [[NSMutableParagraphStyle alloc] init];
        style.alignment = NSTextAlignmentCenter;
        UIFont *font = [UIFont systemFontOfSize:size * 0.56];
        NSDictionary *attributes = @{
            NSFontAttributeName: font,
            NSParagraphStyleAttributeName: style,
            NSForegroundColorAttributeName: [UIColor whiteColor]
        };
        CGSize textSize = [text sizeWithAttributes:attributes];
        [text drawInRect:CGRectMake(0, (size - textSize.height) / 2.0, size, textSize.height) withAttributes:attributes];
    }];
}

#pragma mark - Fullscreen browser

@interface MuseBrowserViewController : UIViewController <WKNavigationDelegate, WKUIDelegate>
@property (nonatomic, copy) void (^onClose)(void);
@property (nonatomic, strong) WKWebView *webView;
@property (nonatomic, strong) UIView *topBar;
@property (nonatomic, strong) UIProgressView *progressView;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UIButton *closeButton;
@property (nonatomic, strong) UIButton *reloadButton;
@property (nonatomic, strong) UIButton *safariButton;
@end

@implementation MuseBrowserViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor systemBackgroundColor];

    WKWebViewConfiguration *config = [[WKWebViewConfiguration alloc] init];
    config.allowsInlineMediaPlayback = YES;
    config.defaultWebpagePreferences.allowsContentJavaScript = YES;
    config.websiteDataStore = [WKWebsiteDataStore defaultDataStore];
    config.mediaTypesRequiringUserActionForPlayback = WKAudiovisualMediaTypeNone;

    WKWebView *webView = [[WKWebView alloc] initWithFrame:CGRectZero configuration:config];
    webView.navigationDelegate = self;
    webView.UIDelegate = self;
    webView.allowsBackForwardNavigationGestures = YES;

    NSString *version = [[UIDevice currentDevice] systemVersion];
    NSString *osVersion = [version stringByReplacingOccurrencesOfString:@"." withString:@"_"];
    webView.customUserAgent = [NSString stringWithFormat:
        @"Mozilla/5.0 (iPhone; CPU iPhone OS %@ like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/%@ Mobile/15E148 Safari/604.1",
        osVersion, version];

    [webView addObserver:self forKeyPath:@"estimatedProgress" options:NSKeyValueObservingOptionNew context:NULL];
    [webView addObserver:self forKeyPath:@"title" options:NSKeyValueObservingOptionNew context:NULL];
    self.webView = webView;
    [self.view addSubview:webView];

    [self buildTopBar];

    [webView loadRequest:[NSURLRequest requestWithURL:[NSURL URLWithString:@"https://meta.ai/"]]];
}

- (void)dealloc {
    [self.webView removeObserver:self forKeyPath:@"estimatedProgress"];
    [self.webView removeObserver:self forKeyPath:@"title"];
}

- (void)buildTopBar {
    UIView *bar = [[UIView alloc] init];
    bar.backgroundColor = [UIColor secondarySystemBackgroundColor];
    self.topBar = bar;
    [self.view addSubview:bar];

    UIButton *close = [UIButton buttonWithType:UIButtonTypeSystem];
    [close setImage:[UIImage systemImageNamed:@"xmark"] forState:UIControlStateNormal];
    close.tintColor = [UIColor labelColor];
    [close addTarget:self action:@selector(closeTapped) forControlEvents:UIControlEventTouchUpInside];
    self.closeButton = close;
    [self.view addSubview:close];

    UIButton *reload = [UIButton buttonWithType:UIButtonTypeSystem];
    [reload setImage:[UIImage systemImageNamed:@"arrow.clockwise"] forState:UIControlStateNormal];
    reload.tintColor = [UIColor labelColor];
    [reload addTarget:self action:@selector(reloadTapped) forControlEvents:UIControlEventTouchUpInside];
    self.reloadButton = reload;
    [self.view addSubview:reload];

    UIButton *safari = [UIButton buttonWithType:UIButtonTypeSystem];
    [safari setImage:[UIImage systemImageNamed:@"safari"] forState:UIControlStateNormal];
    safari.tintColor = [UIColor labelColor];
    [safari addTarget:self action:@selector(safariTapped) forControlEvents:UIControlEventTouchUpInside];
    self.safariButton = safari;
    [self.view addSubview:safari];

    UILabel *label = [[UILabel alloc] init];
    label.text = @"Muse";
    label.font = [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold];
    label.textColor = [UIColor labelColor];
    label.textAlignment = NSTextAlignmentCenter;
    self.titleLabel = label;
    [self.view addSubview:label];

    UIProgressView *progress = [[UIProgressView alloc] initWithProgressViewStyle:UIProgressViewStyleBar];
    progress.progressTintColor = [UIColor colorWithRed:0.03 green:0.42 blue:1.0 alpha:1.0];
    progress.hidden = YES;
    self.progressView = progress;
    [self.view addSubview:progress];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];

    CGRect bounds = self.view.bounds;
    CGFloat width = bounds.size.width;
    CGFloat height = bounds.size.height;
    CGFloat top = self.view.safeAreaInsets.top;
    CGFloat barHeight = 48.0;

    self.topBar.frame = CGRectMake(0, 0, width, top + barHeight);

    CGFloat y = top + (barHeight - 36.0) / 2.0;
    self.closeButton.frame = CGRectMake(8, y, 36, 36);
    self.safariButton.frame = CGRectMake(width - 44, y, 36, 36);
    self.reloadButton.frame = CGRectMake(width - 80, y, 36, 36);
    self.titleLabel.frame = CGRectMake(48, top, width - 48 - 88, barHeight);

    self.webView.frame = CGRectMake(0, top + barHeight, width, height - top - barHeight);
    self.progressView.frame = CGRectMake(0, top + barHeight - 2, width, 2);
}

- (void)observeValueForKeyPath:(NSString *)keyPath ofObject:(id)object change:(NSDictionary<NSKeyValueChangeKey, id> *)change context:(void *)context {
    if ([keyPath isEqualToString:@"estimatedProgress"]) {
        float progress = (float)self.webView.estimatedProgress;
        self.progressView.progress = progress;
        self.progressView.hidden = (progress >= 1.0f);
    } else if ([keyPath isEqualToString:@"title"]) {
        NSString *title = self.webView.title;
        self.titleLabel.text = title.length > 0 ? title : @"Muse";
    }
}

- (void)closeTapped {
    [self.webView stopLoading];
    __weak typeof(self) weakSelf = self;
    [self dismissViewControllerAnimated:YES completion:^{
        if (weakSelf.onClose) {
            weakSelf.onClose();
        }
    }];
}

- (void)reloadTapped {
    [self.webView reload];
}

- (void)safariTapped {
    NSURL *url = self.webView.URL;
    if (!url) {
        url = [NSURL URLWithString:@"https://meta.ai/"];
    }
    [[UIApplication sharedApplication] openURL:url options:@{} completionHandler:nil];
}

- (WKWebView *)webView:(WKWebView *)webView
    createWebViewWithConfiguration:(WKWebViewConfiguration *)configuration
               forNavigationAction:(WKNavigationAction *)navigationAction
                    windowFeatures:(WKWindowFeatures *)windowFeatures {
    if (navigationAction.targetFrame == nil) {
        [webView loadRequest:navigationAction.request];
    }
    return nil;
}

- (void)webView:(WKWebView *)webView didFinishNavigation:(WKNavigation *)navigation {
    self.progressView.hidden = YES;
}

- (void)webView:(WKWebView *)webView didFailProvisionalNavigation:(WKNavigation *)navigation withError:(NSError *)error {
    self.progressView.hidden = YES;
}

@end

#pragma mark - Floating window

@interface MuseFloatyViewController : UIViewController <WKNavigationDelegate, WKUIDelegate>
@property (nonatomic, copy) void (^onClose)(void);
@property (nonatomic, copy) void (^onExpand)(void);
@property (nonatomic, copy) void (^onSettings)(void);
@property (nonatomic, strong) WKWebView *webView;
@property (nonatomic, strong) UIView *panel;
@property (nonatomic, strong) UIView *header;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UIButton *closeButton;
@property (nonatomic, strong) UIButton *expandButton;
@property (nonatomic, strong) UIButton *settingsButton;
@property (nonatomic, assign) CGRect panelFrame;
@property (nonatomic, assign) BOOL didLayout;
@end

@implementation MuseFloatyViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor clearColor];
    self.view.opaque = NO;

    UIView *panel = [[UIView alloc] init];
    panel.backgroundColor = [UIColor systemBackgroundColor];
    panel.layer.cornerRadius = 24.0;
    panel.layer.masksToBounds = YES;
    panel.layer.borderWidth = 0.5;
    panel.layer.borderColor = [UIColor colorWithWhite:0.5 alpha:0.3].CGColor;
    [self.view addSubview:panel];
    self.panel = panel;

    UIView *header = [[UIView alloc] init];
    header.backgroundColor = [UIColor secondarySystemBackgroundColor];
    [panel addSubview:header];
    self.header = header;

    UILabel *title = [[UILabel alloc] init];
    title.text = @"Muse";
    title.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
    title.textColor = [UIColor labelColor];
    title.textAlignment = NSTextAlignmentCenter;
    [header addSubview:title];
    self.titleLabel = title;

    UIButton *close = [UIButton buttonWithType:UIButtonTypeSystem];
    [close setImage:[UIImage systemImageNamed:@"xmark"] forState:UIControlStateNormal];
    close.tintColor = [UIColor labelColor];
    [close addTarget:self action:@selector(closeTapped) forControlEvents:UIControlEventTouchUpInside];
    [header addSubview:close];
    self.closeButton = close;

    UIButton *expand = [UIButton buttonWithType:UIButtonTypeSystem];
    [expand setImage:[UIImage systemImageNamed:@"arrow.up.left.and.arrow.down.right"] forState:UIControlStateNormal];
    expand.tintColor = [UIColor labelColor];
    [expand addTarget:self action:@selector(expandTapped) forControlEvents:UIControlEventTouchUpInside];
    [header addSubview:expand];
    self.expandButton = expand;

    UIButton *settings = [UIButton buttonWithType:UIButtonTypeSystem];
    [settings setImage:[UIImage systemImageNamed:@"gearshape"] forState:UIControlStateNormal];
    settings.tintColor = [UIColor labelColor];
    [settings addTarget:self action:@selector(settingsTapped) forControlEvents:UIControlEventTouchUpInside];
    [header addSubview:settings];
    self.settingsButton = settings;

    UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(handleHeaderPan:)];
    [header addGestureRecognizer:pan];

    WKWebViewConfiguration *config = [[WKWebViewConfiguration alloc] init];
    config.allowsInlineMediaPlayback = YES;
    config.defaultWebpagePreferences.allowsContentJavaScript = YES;
    config.websiteDataStore = [WKWebsiteDataStore defaultDataStore];
    config.mediaTypesRequiringUserActionForPlayback = WKAudiovisualMediaTypeNone;

    WKWebView *webView = [[WKWebView alloc] initWithFrame:CGRectZero configuration:config];
    webView.navigationDelegate = self;
    webView.UIDelegate = self;
    webView.allowsBackForwardNavigationGestures = YES;

    NSString *version = [[UIDevice currentDevice] systemVersion];
    NSString *osVersion = [version stringByReplacingOccurrencesOfString:@"." withString:@"_"];
    webView.customUserAgent = [NSString stringWithFormat:
        @"Mozilla/5.0 (iPhone; CPU iPhone OS %@ like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/%@ Mobile/15E148 Safari/604.1",
        osVersion, version];

    [panel addSubview:webView];
    self.webView = webView;
    [webView loadRequest:[NSURLRequest requestWithURL:[NSURL URLWithString:@"https://meta.ai/"]]];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGRect bounds = self.view.bounds;
    if (!self.didLayout) {
        self.didLayout = YES;
        CGFloat w = MIN(bounds.size.width - 24.0, 332.0);
        CGFloat h = MIN(bounds.size.height * 0.58, 456.0);
        self.panelFrame = CGRectMake((bounds.size.width - w) / 2.0, bounds.size.height - h - 96.0, w, h);
    }
    [self applyPanelFrame];
}

- (void)applyPanelFrame {
    CGRect bounds = self.view.bounds;
    CGFloat w = self.panelFrame.size.width;
    CGFloat h = self.panelFrame.size.height;
    CGFloat x = MAX(6.0, MIN(bounds.size.width - w - 6.0, self.panelFrame.origin.x));
    CGFloat y = MAX(40.0, MIN(bounds.size.height - h - 6.0, self.panelFrame.origin.y));
    self.panelFrame = CGRectMake(x, y, w, h);

    self.panel.frame = self.panelFrame;
    self.header.frame = CGRectMake(0, 0, w, 46.0);
    self.closeButton.frame = CGRectMake(6, 6, 34, 34);
    self.expandButton.frame = CGRectMake(w - 40, 6, 34, 34);
    self.settingsButton.frame = CGRectMake(w - 76, 6, 34, 34);
    self.titleLabel.frame = CGRectMake(46, 0, w - 92, 46.0);
    self.webView.frame = CGRectMake(0, 46.0, w, h - 46.0);
}

- (void)handleHeaderPan:(UIPanGestureRecognizer *)pan {
    CGPoint translation = [pan translationInView:self.view];
    self.panelFrame = CGRectOffset(self.panelFrame, translation.x, translation.y);
    [pan setTranslation:CGPointZero inView:self.view];
    [self applyPanelFrame];
}

- (void)closeTapped {
    if (self.onClose) {
        self.onClose();
    }
}

- (void)expandTapped {
    if (self.onExpand) {
        self.onExpand();
    }
}

- (void)settingsTapped {
    if (self.onSettings) {
        self.onSettings();
    }
}

- (WKWebView *)webView:(WKWebView *)webView
    createWebViewWithConfiguration:(WKWebViewConfiguration *)configuration
               forNavigationAction:(WKNavigationAction *)navigationAction
                    windowFeatures:(WKWindowFeatures *)windowFeatures {
    if (navigationAction.targetFrame == nil) {
        [webView loadRequest:navigationAction.request];
    }
    return nil;
}

@end

#pragma mark - Settings screen

@interface MuseSettingsViewController : UIViewController <PHPickerViewControllerDelegate, UITextFieldDelegate>
@property (nonatomic, strong) UIBarButtonItem *doneItem;
@property (nonatomic, strong) UISegmentedControl *typeControl;
@property (nonatomic, strong) UITextField *emojiField;
@property (nonatomic, strong) UIButton *pickButton;
@property (nonatomic, strong) UISegmentedControl *shapeControl;
@property (nonatomic, strong) UISlider *sizeSlider;
@property (nonatomic, strong) UILabel *sizeLabel;
@end

@implementation MuseSettingsViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor systemGroupedBackgroundColor];
    self.title = @"Muse 插件设置";
    self.doneItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemDone target:self action:@selector(doneTapped)];
    self.navigationItem.rightBarButtonItem = self.doneItem;

    UIScrollView *scroll = [[UIScrollView alloc] init];
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    scroll.alwaysBounceVertical = YES;
    [self.view addSubview:scroll];

    UIStackView *stack = [[UIStackView alloc] init];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 18.0;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [scroll addSubview:stack];

    [NSLayoutConstraint activateConstraints:@[
        [scroll.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
        [scroll.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [scroll.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [scroll.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
        [stack.topAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.topAnchor constant:16.0],
        [stack.leadingAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.leadingAnchor constant:16.0],
        [stack.trailingAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.trailingAnchor constant:-16.0],
        [stack.bottomAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.bottomAnchor constant:-24.0]
    ]];

    MuseSettings *settings = [MuseSettings shared];

    UILabel *iconCaption = [self caption:@"浮窗图标"];

    UISegmentedControl *typeControl = [[UISegmentedControl alloc] initWithItems:@[@"默认", @"Emoji", @"图片"]];
    typeControl.selectedSegmentIndex = MIN(MAX(settings.iconType, 0), 2);
    [typeControl addTarget:self action:@selector(typeChanged:) forControlEvents:UIControlEventValueChanged];
    self.typeControl = typeControl;

    UITextField *emojiField = [[UITextField alloc] init];
    emojiField.borderStyle = UITextBorderStyleRoundedRect;
    emojiField.placeholder = @"输入一个 emoji 或 1~2 个字";
    emojiField.text = settings.emoji;
    emojiField.font = [UIFont systemFontOfSize:22];
    emojiField.textAlignment = NSTextAlignmentCenter;
    emojiField.returnKeyType = UIReturnKeyDone;
    emojiField.delegate = self;
    [emojiField addTarget:self action:@selector(emojiChanged:) forControlEvents:UIControlEventEditingChanged];
    self.emojiField = emojiField;

    UIButton *pick = [UIButton buttonWithType:UIButtonTypeSystem];
    [pick setTitle:@"从相册选择图片…" forState:UIControlStateNormal];
    [pick addTarget:self action:@selector(pickImage) forControlEvents:UIControlEventTouchUpInside];
    pick.titleLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightMedium];
    pick.contentEdgeInsets = UIEdgeInsetsMake(8, 0, 8, 0);
    self.pickButton = pick;

    [stack addArrangedSubview:[self cardWithViews:@[iconCaption, typeControl, emojiField, pick]]];

    UILabel *shapeCaption = [self caption:@"形状"];
    UISegmentedControl *shapeControl = [[UISegmentedControl alloc] initWithItems:@[@"圆形", @"圆角", @"方形"]];
    shapeControl.selectedSegmentIndex = MIN(MAX(settings.shape, 0), 2);
    [shapeControl addTarget:self action:@selector(shapeChanged:) forControlEvents:UIControlEventValueChanged];
    self.shapeControl = shapeControl;
    [stack addArrangedSubview:[self cardWithViews:@[shapeCaption, shapeControl]]];

    UILabel *sizeCaption = [self caption:@"大小"];
    UISlider *slider = [[UISlider alloc] init];
    slider.minimumValue = 44.0;
    slider.maximumValue = 72.0;
    slider.value = settings.iconSize;
    [slider addTarget:self action:@selector(sizeChanged:) forControlEvents:UIControlEventValueChanged];
    self.sizeSlider = slider;

    UILabel *sizeLabel = [[UILabel alloc] init];
    sizeLabel.font = [UIFont monospacedDigitSystemFontOfSize:15 weight:UIFontWeightMedium];
    sizeLabel.textColor = [UIColor secondaryLabelColor];
    sizeLabel.textAlignment = NSTextAlignmentRight;
    sizeLabel.text = [NSString stringWithFormat:@"%.0f pt", settings.iconSize];
    [sizeLabel.widthAnchor constraintEqualToConstant:56.0].active = YES;
    self.sizeLabel = sizeLabel;

    UIStackView *sizeRow = [[UIStackView alloc] initWithArrangedSubviews:@[slider, sizeLabel]];
    sizeRow.axis = UILayoutConstraintAxisHorizontal;
    sizeRow.spacing = 12.0;
    sizeRow.alignment = UIStackViewAlignmentCenter;
    [stack addArrangedSubview:[self cardWithViews:@[sizeCaption, sizeRow]]];

    UIButton *reset = [UIButton buttonWithType:UIButtonTypeSystem];
    [reset setTitle:@"恢复默认" forState:UIControlStateNormal];
    [reset setTitleColor:[UIColor systemRedColor] forState:UIControlStateNormal];
    reset.titleLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightMedium];
    reset.contentEdgeInsets = UIEdgeInsetsMake(8, 0, 8, 0);
    [reset addTarget:self action:@selector(resetTapped) forControlEvents:UIControlEventTouchUpInside];
    [stack addArrangedSubview:[self cardWithViews:@[reset]]];

    UILabel *footer = [[UILabel alloc] init];
    footer.text = @"提示：长按微信里的悬浮球也能打开这个设置页。点击悬浮球会以悬浮小窗打开 Muse，小窗顶部可拖动、可全屏。";
    footer.font = [UIFont systemFontOfSize:12];
    footer.textColor = [UIColor secondaryLabelColor];
    footer.numberOfLines = 0;
    [stack addArrangedSubview:footer];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    BOOL pushed = self.navigationController.viewControllers.count > 1;
    self.navigationItem.rightBarButtonItem = pushed ? nil : self.doneItem;
}

- (void)doneTapped {
    if (self.navigationController.viewControllers.count > 1) {
        [self.navigationController popViewControllerAnimated:YES];
    } else {
        [self dismissViewControllerAnimated:YES completion:nil];
    }
}

- (UILabel *)caption:(NSString *)text {
    UILabel *label = [[UILabel alloc] init];
    label.text = text;
    label.font = [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
    label.textColor = [UIColor secondaryLabelColor];
    return label;
}

- (UIView *)cardWithViews:(NSArray<UIView *> *)views {
    UIView *card = [[UIView alloc] init];
    card.backgroundColor = [UIColor secondarySystemGroupedBackgroundColor];
    card.layer.cornerRadius = 14.0;
    card.translatesAutoresizingMaskIntoConstraints = NO;

    UIStackView *inner = [[UIStackView alloc] initWithArrangedSubviews:views];
    inner.axis = UILayoutConstraintAxisVertical;
    inner.spacing = 12.0;
    inner.translatesAutoresizingMaskIntoConstraints = NO;
    [card addSubview:inner];

    [NSLayoutConstraint activateConstraints:@[
        [inner.topAnchor constraintEqualToAnchor:card.topAnchor constant:14.0],
        [inner.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:14.0],
        [inner.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-14.0],
        [inner.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-14.0]
    ]];
    return card;
}

- (void)typeChanged:(UISegmentedControl *)sender {
    [MuseSettings shared].iconType = sender.selectedSegmentIndex;
    [[MuseSettings shared] save];
}

- (void)emojiChanged:(UITextField *)field {
    [MuseSettings shared].emoji = field.text;
    [[MuseSettings shared] save];
}

- (void)shapeChanged:(UISegmentedControl *)sender {
    [MuseSettings shared].shape = sender.selectedSegmentIndex;
    [[MuseSettings shared] save];
}

- (void)sizeChanged:(UISlider *)slider {
    [MuseSettings shared].iconSize = round(slider.value);
    self.sizeLabel.text = [NSString stringWithFormat:@"%.0f pt", slider.value];
    [[MuseSettings shared] save];
}

- (void)resetTapped {
    [[MuseSettings shared] resetAll];
    [self syncControls];
}

- (void)syncControls {
    MuseSettings *settings = [MuseSettings shared];
    self.typeControl.selectedSegmentIndex = MIN(MAX(settings.iconType, 0), 2);
    self.emojiField.text = settings.emoji;
    self.shapeControl.selectedSegmentIndex = MIN(MAX(settings.shape, 0), 2);
    self.sizeSlider.value = settings.iconSize;
    self.sizeLabel.text = [NSString stringWithFormat:@"%.0f pt", settings.iconSize];
}

- (void)pickImage {
    PHPickerConfiguration *config = [[PHPickerConfiguration alloc] init];
    config.filter = [PHPickerFilter imagesFilter];
    config.selectionLimit = 1;
    PHPickerViewController *picker = [[PHPickerViewController alloc] initWithConfiguration:config];
    picker.delegate = self;
    [self presentViewController:picker animated:YES completion:nil];
}

- (void)picker:(PHPickerViewController *)picker didFinishPicking:(NSArray<PHPickerResult *> *)results {
    [picker dismissViewControllerAnimated:YES completion:nil];
    if (results.count == 0) {
        return;
    }
    NSItemProvider *provider = results.firstObject.itemProvider;
    if (![provider canLoadObjectOfClass:[UIImage class]]) {
        return;
    }
    __weak typeof(self) weakSelf = self;
    [provider loadObjectOfClass:[UIImage class] completionHandler:^(id<NSItemProviderReading> object, NSError *error) {
        if (![object isKindOfClass:[UIImage class]]) {
            return;
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            [[MuseSettings shared] saveImage:(UIImage *)object];
            [MuseSettings shared].iconType = 2;
            [[MuseSettings shared] save];
            [weakSelf syncControls];
        });
    }];
}

- (BOOL)textFieldShouldReturn:(UITextField *)textField {
    [textField resignFirstResponder];
    return YES;
}

@end

#pragma mark - Overlay

@interface MusePassthroughView : UIView
@end

@implementation MusePassthroughView

- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *hit = [super hitTest:point withEvent:event];
    return hit == self ? nil : hit;
}

@end

@interface MuseOverlayWindow : UIWindow
@end

@implementation MuseOverlayWindow

- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *hit = [super hitTest:point withEvent:event];
    if (hit == self) {
        return nil;
    }
    return hit;
}

@end

@interface MuseOverlayRootController : UIViewController
@property (nonatomic, copy) void (^layoutBlock)(void);
@end

@implementation MuseOverlayRootController

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    if (self.layoutBlock) {
        self.layoutBlock();
    }
}

@end

@interface MuseOverlay : NSObject
+ (instancetype)shared;
- (void)install;
- (void)applySettings;
@end

@interface MuseOverlay ()
@property (nonatomic, strong) UIWindow *window;
@property (nonatomic, strong) UIButton *button;
@property (nonatomic, strong) CAGradientLayer *gradient;
@property (nonatomic, assign) CGPoint savedCenter;
@property (nonatomic, assign) NSInteger retries;
@property (nonatomic, assign) BOOL didToast;
@property (nonatomic, strong) UIWindow *floatWindow;
@property (nonatomic, strong) MuseFloatyViewController *floatController;
@property (nonatomic, weak) UIWindow *previousKeyWindow;
@end

@implementation MuseOverlay

+ (instancetype)shared {
    static MuseOverlay *instance;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[MuseOverlay alloc] init];
    });
    return instance;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        [[NSNotificationCenter defaultCenter] addObserverForName:kMuseSettingsChanged
                                                          object:nil
                                                           queue:[NSOperationQueue mainQueue]
                                                      usingBlock:^(NSNotification *note) {
            [[MuseOverlay shared] applySettings];
        }];
    }
    return self;
}

- (UIWindowScene *)activeScene {
    for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
        if (scene.activationState == UISceneActivationStateForegroundActive && [scene isKindOfClass:[UIWindowScene class]]) {
            return (UIWindowScene *)scene;
        }
    }
    for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
        if ([scene isKindOfClass:[UIWindowScene class]]) {
            return (UIWindowScene *)scene;
        }
    }
    return nil;
}

- (UIWindow *)currentKeyWindow {
    for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
        if (![scene isKindOfClass:[UIWindowScene class]]) {
            continue;
        }
        for (UIWindow *window in ((UIWindowScene *)scene).windows) {
            if (window.isKeyWindow) {
                return window;
            }
        }
    }
    for (UIWindow *window in [UIApplication sharedApplication].windows) {
        if (window.isKeyWindow) {
            return window;
        }
    }
    return nil;
}

- (void)install {
    if (self.window) {
        self.window.hidden = NO;
        return;
    }

    UIWindowScene *scene = [self activeScene];
    UIWindow *keyWindow = [self currentKeyWindow];
    if (!scene && !keyWindow) {
        if (self.retries < 30) {
            self.retries += 1;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                [[MuseOverlay shared] install];
            });
        }
        return;
    }
    self.retries = 0;

    MuseOverlayWindow *win;
    if (scene) {
        win = [[MuseOverlayWindow alloc] initWithWindowScene:scene];
    } else {
        win = [[MuseOverlayWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
    }
    win.windowLevel = UIWindowLevelAlert - 100;
    win.backgroundColor = [UIColor clearColor];

    MuseOverlayRootController *root = [[MuseOverlayRootController alloc] init];
    root.view = [[MusePassthroughView alloc] initWithFrame:[UIScreen mainScreen].bounds];
    root.view.backgroundColor = [UIColor clearColor];
    win.rootViewController = root;
    self.window = win;

    UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
    button.layer.masksToBounds = YES;

    CAGradientLayer *gradient = [CAGradientLayer layer];
    gradient.colors = @[
        (id)[UIColor colorWithRed:0.03 green:0.42 blue:1.0 alpha:1.0].CGColor,
        (id)[UIColor colorWithRed:0.58 green:0.24 blue:0.98 alpha:1.0].CGColor
    ];
    gradient.startPoint = CGPointMake(0, 0);
    gradient.endPoint = CGPointMake(1, 1);
    [button.layer addSublayer:gradient];
    self.gradient = gradient;

    [button addTarget:self action:@selector(openMuse) forControlEvents:UIControlEventTouchUpInside];
    UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(handlePan:)];
    [button addGestureRecognizer:pan];
    UILongPressGestureRecognizer *longPress = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(handleLongPress:)];
    longPress.minimumPressDuration = 0.45;
    [button addGestureRecognizer:longPress];

    [root.view addSubview:button];
    self.button = button;

    CGSize screen = [UIScreen mainScreen].bounds.size;
    self.savedCenter = CGPointMake(screen.width - 44.0, screen.height * 0.6);

    __weak typeof(self) weakSelf = self;
    root.layoutBlock = ^{
        [weakSelf layoutButton];
    };

    [self applySettings];

    win.hidden = NO;
    [self layoutButton];
    [self showLoadedToast];
}

- (void)applySettings {
    if (!self.button) {
        return;
    }
    MuseSettings *settings = [MuseSettings shared];
    CGFloat size = settings.iconSize;
    if (size < 44.0) {
        size = 44.0;
    }
    if (size > 72.0) {
        size = 72.0;
    }

    CGRect bounds = CGRectMake(0, 0, size, size);
    self.button.bounds = bounds;

    CGFloat radius;
    if (settings.shape == 0) {
        radius = size / 2.0;
    } else if (settings.shape == 1) {
        radius = size * 0.26;
    } else {
        radius = 6.0;
    }
    self.button.layer.cornerRadius = radius;
    self.gradient.frame = bounds;
    self.gradient.cornerRadius = radius;

    self.button.tintColor = [UIColor whiteColor];

    if (settings.iconType == 1) {
        UIImage *emojiImage = MuseEmojiImage(settings.emoji, size);
        [self.button setBackgroundImage:nil forState:UIControlStateNormal];
        [self.button setImage:[emojiImage imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal] forState:UIControlStateNormal];
    } else if (settings.iconType == 2) {
        UIImage *image = [settings customImage];
        [self.button setImage:nil forState:UIControlStateNormal];
        if (image) {
            [self.button setBackgroundImage:image forState:UIControlStateNormal];
        } else {
            [self.button setBackgroundImage:nil forState:UIControlStateNormal];
            [self.button setImage:[UIImage systemImageNamed:@"photo"] forState:UIControlStateNormal];
        }
    } else {
        [self.button setBackgroundImage:nil forState:UIControlStateNormal];
        [self.button setImage:[UIImage systemImageNamed:@"sparkles"] forState:UIControlStateNormal];
    }
    self.button.imageView.contentMode = UIViewContentModeScaleAspectFit;

    [self layoutButton];
}

- (void)showLoadedToast {
    if (self.didToast || !self.button || !self.button.superview) {
        return;
    }
    self.didToast = YES;

    UIView *container = self.button.superview;
    UILabel *toast = [[UILabel alloc] init];
    toast.text = @"  Muse 已加载 · 长按悬浮球可设置  ";
    toast.font = [UIFont systemFontOfSize:13 weight:UIFontWeightMedium];
    toast.textColor = [UIColor whiteColor];
    toast.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.72];
    toast.layer.cornerRadius = 15;
    toast.layer.masksToBounds = YES;
    toast.textAlignment = NSTextAlignmentCenter;
    toast.userInteractionEnabled = NO;
    toast.alpha = 0;
    [container addSubview:toast];

    CGSize size = [toast sizeThatFits:CGSizeMake(320, 40)];
    CGFloat width = size.width + 8.0;
    CGFloat top = 60.0;
    UIWindowScene *scene = self.window.windowScene;
    if (scene) {
        top = scene.statusBarManager.statusBarFrame.size.height + 30.0;
    }
    toast.frame = CGRectMake((container.bounds.size.width - width) / 2.0, top, width, 30);

    [UIView animateWithDuration:0.2 animations:^{
        toast.alpha = 1.0;
    } completion:^(BOOL finished) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.6 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [UIView animateWithDuration:0.35 animations:^{
                toast.alpha = 0.0;
            } completion:^(BOOL done) {
                [toast removeFromSuperview];
            }];
        });
    }];
}

- (void)layoutButton {
    if (!self.button || !self.button.superview) {
        return;
    }
    UIView *container = self.button.superview;
    CGSize size = container.bounds.size;
    if (size.width < 1.0 || size.height < 1.0) {
        return;
    }

    CGFloat half = MAX(self.button.bounds.size.width, self.button.bounds.size.height) / 2.0;
    CGFloat x = self.savedCenter.x;
    CGFloat y = self.savedCenter.y;
    x = MAX(half + 4.0, MIN(size.width - half - 4.0, x));
    y = MAX(half + 4.0, MIN(size.height - half - 4.0, y));
    self.savedCenter = CGPointMake(x, y);
    self.button.center = CGPointMake(x, y);
}

- (void)handlePan:(UIPanGestureRecognizer *)pan {
    UIView *container = pan.view.superview;
    if (!container) {
        return;
    }

    CGPoint translation = [pan translationInView:container];
    CGPoint center = pan.view.center;
    center.x += translation.x;
    center.y += translation.y;
    pan.view.center = center;
    [pan setTranslation:CGPointZero inView:container];

    if (pan.state == UIGestureRecognizerStateEnded || pan.state == UIGestureRecognizerStateCancelled) {
        CGSize size = container.bounds.size;
        CGFloat half = MAX(self.button.bounds.size.width, self.button.bounds.size.height) / 2.0;
        CGFloat x = pan.view.center.x;
        CGFloat y = pan.view.center.y;
        x = (x < size.width / 2.0) ? (half + 6.0) : (size.width - half - 6.0);
        y = MAX(half + 6.0, MIN(size.height - half - 6.0, y));

        __weak typeof(self) weakSelf = self;
        [UIView animateWithDuration:0.25 animations:^{
            pan.view.center = CGPointMake(x, y);
        } completion:^(BOOL finished) {
            weakSelf.savedCenter = CGPointMake(x, y);
        }];
    }
}

- (void)handleLongPress:(UILongPressGestureRecognizer *)press {
    if (press.state == UIGestureRecognizerStateBegan) {
        [self presentSettings];
    }
}

- (UIViewController *)topViewController {
    UIWindow *keyWindow = [self currentKeyWindow];
    if (!keyWindow) {
        return nil;
    }
    UIViewController *controller = keyWindow.rootViewController;
    while (controller.presentedViewController) {
        controller = controller.presentedViewController;
    }
    return controller;
}

- (void)openMuse {
    if (self.floatWindow) {
        return;
    }

    UIWindowScene *scene = [self activeScene];
    UIWindow *previous = [self currentKeyWindow];

    MuseOverlayWindow *win;
    if (scene) {
        win = [[MuseOverlayWindow alloc] initWithWindowScene:scene];
    } else {
        win = [[MuseOverlayWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
    }
    win.windowLevel = UIWindowLevelAlert - 50;
    win.backgroundColor = [UIColor clearColor];

    MuseFloatyViewController *controller = [[MuseFloatyViewController alloc] init];
    win.rootViewController = controller;

    __weak typeof(self) weakSelf = self;
    controller.onClose = ^{
        [weakSelf closeFloaty];
    };
    controller.onExpand = ^{
        [weakSelf expandFloaty];
    };
    controller.onSettings = ^{
        [weakSelf presentSettings];
    };

    self.floatWindow = win;
    self.floatController = controller;
    self.previousKeyWindow = previous;

    win.hidden = NO;
    [win makeKeyAndVisible];
    self.window.hidden = YES;
}

- (void)closeFloaty {
    if (!self.floatWindow) {
        return;
    }
    UIWindow *previous = self.previousKeyWindow;
    self.floatWindow.hidden = YES;
    self.floatWindow = nil;
    self.floatController = nil;
    self.previousKeyWindow = nil;
    self.window.hidden = NO;
    if (previous && !previous.hidden) {
        [previous makeKeyWindow];
    }
}

- (void)expandFloaty {
    [self closeFloaty];
    dispatch_async(dispatch_get_main_queue(), ^{
        [self presentFullScreen];
    });
}

- (void)presentFullScreen {
    UIViewController *top = [self topViewController];
    if (!top) {
        return;
    }
    MuseBrowserViewController *controller = [[MuseBrowserViewController alloc] init];
    controller.modalPresentationStyle = UIModalPresentationFullScreen;
    __weak typeof(self) weakSelf = self;
    controller.onClose = ^{
        weakSelf.window.hidden = NO;
    };
    self.window.hidden = YES;
    [top presentViewController:controller animated:YES completion:nil];
}

- (void)presentSettings {
    UIViewController *presenter = self.floatController;
    if (!presenter) {
        presenter = [self topViewController];
    }
    if (!presenter) {
        return;
    }
    if ([presenter isKindOfClass:[UINavigationController class]]) {
        UINavigationController *nav = (UINavigationController *)presenter;
        if ([nav.topViewController isKindOfClass:[MuseSettingsViewController class]]) {
            return;
        }
    }

    MuseSettingsViewController *controller = [[MuseSettingsViewController alloc] init];
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:controller];
    nav.modalPresentationStyle = UIModalPresentationPageSheet;
    [presenter presentViewController:nav animated:YES completion:nil];
}

@end

#pragma mark - WCPlugins registration

static BOOL gMuseWCPluginsRegistered = NO;

static BOOL MuseRegisterWCPlugins(void) {
    if (gMuseWCPluginsRegistered) {
        return YES;
    }
    Class managerClass = NSClassFromString(@"WCPluginsMgr");
    if (!managerClass) {
        return NO;
    }

    id manager = nil;
    BOOL rewriteVariant = NO;
    SEL sharedMgrSelector = NSSelectorFromString(@"sharedMgr");
    SEL sharedInstanceSelector = NSSelectorFromString(@"sharedInstance");
    if ([managerClass respondsToSelector:sharedMgrSelector]) {
        manager = ((id (*)(id, SEL))objc_msgSend)((id)managerClass, sharedMgrSelector);
        rewriteVariant = YES;
    } else if ([managerClass respondsToSelector:sharedInstanceSelector]) {
        manager = ((id (*)(id, SEL))objc_msgSend)((id)managerClass, sharedInstanceSelector);
    }
    if (!manager) {
        return NO;
    }

    SEL registerSelector = NSSelectorFromString(@"registerControllerWithTitle:version:controller:");
    if (![manager respondsToSelector:registerSelector]) {
        return NO;
    }

    id controllerArgument = nil;
    if (rewriteVariant) {
        controllerArgument = [[MuseSettingsViewController alloc] init];
    } else {
        controllerArgument = @"MuseSettingsViewController";
    }

    NSMethodSignature *signature = [manager methodSignatureForSelector:registerSelector];
    if (!signature) {
        return NO;
    }
    NSInvocation *invocation = [NSInvocation invocationWithMethodSignature:signature];
    invocation.target = manager;
    invocation.selector = registerSelector;
    NSString *title = @"Muse";
    NSString *version = @"1.0.3";
    [invocation setArgument:&title atIndex:2];
    [invocation setArgument:&version atIndex:3];
    [invocation setArgument:&controllerArgument atIndex:4];
    [invocation invoke];

    gMuseWCPluginsRegistered = YES;
    return YES;
}

static void MuseRegisterWCPluginsWithRetry(NSInteger attempt) {
    if (MuseRegisterWCPlugins()) {
        return;
    }
    if (attempt < 30) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            MuseRegisterWCPluginsWithRetry(attempt + 1);
        });
    }
}

#pragma mark - Entry

static void MuseInstallAfter(double seconds) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(seconds * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [[MuseOverlay shared] install];
    });
}

__attribute__((constructor))
static void MusePluginInit(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
        void (^handler)(NSNotification *) = ^(NSNotification *note) {
            MuseInstallAfter(0.3);
            MuseRegisterWCPluginsWithRetry(0);
        };
        [center addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:[NSOperationQueue mainQueue] usingBlock:handler];
        [center addObserverForName:UIWindowDidBecomeKeyNotification object:nil queue:[NSOperationQueue mainQueue] usingBlock:handler];
        [center addObserverForName:UIApplicationDidFinishLaunchingNotification object:nil queue:[NSOperationQueue mainQueue] usingBlock:handler];
        [center addObserverForName:UISceneDidActivateNotification object:nil queue:[NSOperationQueue mainQueue] usingBlock:handler];

        MuseInstallAfter(1.0);
        MuseInstallAfter(2.5);
        MuseRegisterWCPluginsWithRetry(0);
    });
}
