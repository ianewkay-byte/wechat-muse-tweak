#import <UIKit/UIKit.h>
#import <objc/message.h>
#import <WebKit/WebKit.h>
#import <PhotosUI/PhotosUI.h>
#import <ImageIO/ImageIO.h>

static NSString *const kMuseSettingsChanged = @"MuseSettingsChanged";

#pragma mark - Settings

@interface MuseSettings : NSObject
+ (instancetype)shared;
- (NSString *)iconPath;
- (NSData *)iconData;
- (void)saveIconData:(NSData *)data;
- (void)clearIcon;
@end

@implementation MuseSettings

+ (instancetype)shared {
    static MuseSettings *instance;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[MuseSettings alloc] init];
    });
    return instance;
}

- (NSString *)iconPath {
    NSString *library = [NSSearchPathForDirectoriesInDomains(NSLibraryDirectory, NSUserDomainMask, YES) firstObject];
    NSString *dir = [library stringByAppendingPathComponent:@"MusePlugin"];
    [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
    return [dir stringByAppendingPathComponent:@"icon"];
}

- (NSData *)iconData {
    return [NSData dataWithContentsOfFile:[self iconPath]];
}

- (void)saveIconData:(NSData *)data {
    if (data.length == 0) {
        [self clearIcon];
        return;
    }
    [data writeToFile:[self iconPath] atomically:YES];
    [[NSNotificationCenter defaultCenter] postNotificationName:kMuseSettingsChanged object:nil];
}

- (void)clearIcon {
    [[NSFileManager defaultManager] removeItemAtPath:[self iconPath] error:nil];
    [[NSNotificationCenter defaultCenter] postNotificationName:kMuseSettingsChanged object:nil];
}

@end

static NSTimeInterval MuseGIFDelay(CGImageSourceRef source, size_t index) {
    NSDictionary *properties = CFBridgingRelease(CGImageSourceCopyPropertiesAtIndex(source, index, NULL));
    NSDictionary *gif = properties[(__bridge NSString *)kCGImagePropertyGIFDictionary];
    if (!gif) {
        return 0.1;
    }
    NSNumber *delay = gif[(__bridge NSString *)kCGImagePropertyGIFUnclampedDelayTime];
    if (!delay || delay.doubleValue <= 0.0) {
        delay = gif[(__bridge NSString *)kCGImagePropertyGIFDelayTime];
    }
    if (!delay || delay.doubleValue <= 0.0) {
        return 0.1;
    }
    return MAX(delay.doubleValue, 0.02);
}

static UIImage *MuseImageFromData(NSData *data) {
    if (data.length == 0) {
        return nil;
    }
    CGImageSourceRef source = CGImageSourceCreateWithData((__bridge CFDataRef)data, NULL);
    if (!source) {
        return [UIImage imageWithData:data];
    }
    size_t count = CGImageSourceGetCount(source);
    if (count <= 1) {
        UIImage *image = [UIImage imageWithData:data];
        CFRelease(source);
        return image;
    }
    NSMutableArray<UIImage *> *frames = [NSMutableArray array];
    NSTimeInterval total = 0;
    for (size_t i = 0; i < count; i++) {
        CGImageRef cgImage = CGImageSourceCreateImageAtIndex(source, i, NULL);
        if (!cgImage) {
            continue;
        }
        [frames addObject:[UIImage imageWithCGImage:cgImage]];
        CGImageRelease(cgImage);
        total += MuseGIFDelay(source, i);
    }
    CFRelease(source);
    if (frames.count == 0) {
        return nil;
    }
    if (total <= 0) {
        total = frames.count * 0.1;
    }
    return [UIImage animatedImageWithImages:frames duration:total];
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

@interface MuseSettingsViewController : UIViewController <PHPickerViewControllerDelegate>
@property (nonatomic, strong) UIBarButtonItem *doneItem;
@property (nonatomic, strong) UIImageView *previewView;
@property (nonatomic, strong) UILabel *stateLabel;
@property (nonatomic, strong) UIButton *clearButton;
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

    UILabel *caption = [self labelWithText:@"悬浮图标" font:[UIFont systemFontOfSize:13 weight:UIFontWeightSemibold] color:[UIColor secondaryLabelColor]];

    UIView *previewBox = [[UIView alloc] init];
    UIImageView *preview = [[UIImageView alloc] init];
    preview.translatesAutoresizingMaskIntoConstraints = NO;
    preview.contentMode = UIViewContentModeScaleAspectFit;
    [previewBox addSubview:preview];
    self.previewView = preview;

    [NSLayoutConstraint activateConstraints:@[
        [preview.centerXAnchor constraintEqualToAnchor:previewBox.centerXAnchor],
        [preview.topAnchor constraintEqualToAnchor:previewBox.topAnchor constant:4.0],
        [preview.bottomAnchor constraintEqualToAnchor:previewBox.bottomAnchor constant:-4.0],
        [preview.widthAnchor constraintEqualToConstant:72.0],
        [preview.heightAnchor constraintEqualToConstant:72.0],
        [previewBox.heightAnchor constraintEqualToConstant:92.0]
    ]];

    UILabel *state = [self labelWithText:@"未选择图片" font:[UIFont systemFontOfSize:13] color:[UIColor secondaryLabelColor]];
    state.textAlignment = NSTextAlignmentCenter;
    self.stateLabel = state;

    UIButton *pick = [UIButton buttonWithType:UIButtonTypeSystem];
    [pick setTitle:@"选择图片（PNG / GIF）" forState:UIControlStateNormal];
    pick.titleLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightMedium];
    pick.contentEdgeInsets = UIEdgeInsetsMake(8, 0, 8, 0);
    [pick addTarget:self action:@selector(pickImage) forControlEvents:UIControlEventTouchUpInside];

    UIButton *clear = [UIButton buttonWithType:UIButtonTypeSystem];
    [clear setTitle:@"清除图片" forState:UIControlStateNormal];
    [clear setTitleColor:[UIColor systemRedColor] forState:UIControlStateNormal];
    clear.titleLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightMedium];
    clear.contentEdgeInsets = UIEdgeInsetsMake(8, 0, 8, 0);
    [clear addTarget:self action:@selector(clearImage) forControlEvents:UIControlEventTouchUpInside];
    self.clearButton = clear;

    [stack addArrangedSubview:[self cardWithViews:@[caption, previewBox, state, pick, clear]]];

    UILabel *footer = [[UILabel alloc] init];
    footer.text = @"支持透明 PNG 和动态 GIF，按原图显示（不裁剪、不加圆形底）。未选择时用默认图标。\n\n提示：长按悬浮球可打开本设置页；点悬浮球会以悬浮小窗打开 Muse。";
    footer.font = [UIFont systemFontOfSize:12];
    footer.textColor = [UIColor secondaryLabelColor];
    footer.numberOfLines = 0;
    [stack addArrangedSubview:footer];

    [self refreshPreview];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    BOOL pushed = self.navigationController.viewControllers.count > 1;
    self.navigationItem.rightBarButtonItem = pushed ? nil : self.doneItem;
    [self refreshPreview];
}

- (void)doneTapped {
    if (self.navigationController.viewControllers.count > 1) {
        [self.navigationController popViewControllerAnimated:YES];
    } else {
        [self dismissViewControllerAnimated:YES completion:nil];
    }
}

- (UILabel *)labelWithText:(NSString *)text font:(UIFont *)font color:(UIColor *)color {
    UILabel *label = [[UILabel alloc] init];
    label.text = text;
    label.font = font;
    label.textColor = color;
    label.numberOfLines = 0;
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

- (void)refreshPreview {
    NSData *data = [[MuseSettings shared] iconData];
    if (data.length == 0) {
        self.previewView.image = nil;
        self.stateLabel.text = @"未选择图片（使用默认图标）";
        self.clearButton.enabled = NO;
    } else {
        self.previewView.image = MuseImageFromData(data);
        self.stateLabel.text = @"已选择自定义图标";
        self.clearButton.enabled = YES;
    }
}

- (void)pickImage {
    PHPickerConfiguration *config = [[PHPickerConfiguration alloc] init];
    config.filter = [PHPickerFilter imagesFilter];
    config.selectionLimit = 1;
    PHPickerViewController *picker = [[PHPickerViewController alloc] initWithConfiguration:config];
    picker.delegate = self;
    [self presentViewController:picker animated:YES completion:nil];
}

- (void)clearImage {
    [[MuseSettings shared] clearIcon];
    [self refreshPreview];
}

- (void)picker:(PHPickerViewController *)picker didFinishPicking:(NSArray<PHPickerResult *> *)results {
    [picker dismissViewControllerAnimated:YES completion:nil];
    if (results.count == 0) {
        return;
    }
    NSItemProvider *provider = results.firstObject.itemProvider;
    NSString *typeIdentifier = provider.registeredTypeIdentifiers.firstObject;
    if (typeIdentifier.length == 0) {
        typeIdentifier = @"public.image";
    }
    __weak typeof(self) weakSelf = self;
    [provider loadDataRepresentationForTypeIdentifier:typeIdentifier completionHandler:^(NSData *data, NSError *error) {
        if (data.length == 0) {
            return;
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            [[MuseSettings shared] saveIconData:data];
            [weakSelf refreshPreview];
        });
    }];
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
@property (nonatomic, strong) UIImageView *iconView;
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

    UIImageView *iconView = [[UIImageView alloc] init];
    iconView.contentMode = UIViewContentModeScaleAspectFit;
    iconView.userInteractionEnabled = NO;
    iconView.frame = button.bounds;
    [button addSubview:iconView];
    self.iconView = iconView;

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
    const CGFloat size = 56.0;
    self.button.bounds = CGRectMake(0, 0, size, size);
    self.iconView.frame = self.button.bounds;

    NSData *data = [[MuseSettings shared] iconData];
    UIImage *image = data.length > 0 ? MuseImageFromData(data) : nil;

    if (image) {
        self.gradient.hidden = YES;
        self.button.layer.cornerRadius = 0.0;
        self.button.layer.masksToBounds = NO;
        self.button.backgroundColor = [UIColor clearColor];
        [self.button setImage:nil forState:UIControlStateNormal];
        self.iconView.hidden = NO;
        self.iconView.image = image;
    } else {
        self.gradient.hidden = NO;
        self.gradient.frame = self.button.bounds;
        self.gradient.cornerRadius = size / 2.0;
        self.button.layer.cornerRadius = size / 2.0;
        self.button.layer.masksToBounds = YES;
        self.button.backgroundColor = [UIColor clearColor];
        self.iconView.hidden = YES;
        self.iconView.image = nil;
        self.button.tintColor = [UIColor whiteColor];
        [self.button setImage:[UIImage systemImageNamed:@"sparkles"] forState:UIControlStateNormal];
    }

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
