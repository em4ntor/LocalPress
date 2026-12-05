#import "TagBridge.h"
#include "fileref.h"
#include <mutex>

// TagLib lazily initializes shared format-specific property maps.
static std::mutex tagMutex;
#include "tpropertymap.h"
#include "tvariant.h"

static bool usable(const TagLib::FileRef &file) {
    return !file.isNull() && file.file()->isValid();
}

NSDictionary<NSString *, NSString *> *LPReadTags(NSString *path) {
    std::lock_guard<std::mutex> guard(tagMutex);
    TagLib::FileRef file(path.fileSystemRepresentation);
    if (!usable(file)) return nil;
    NSMutableDictionary *result = [NSMutableDictionary dictionary];
    auto properties = file.properties();
    for (const auto &entry : properties) {
        if (entry.second.isEmpty()) continue;
        NSString *key = [NSString stringWithUTF8String:entry.first.toCString(true)];
        NSString *value = [NSString stringWithUTF8String:entry.second.front().toCString(true)];
        if (key && value) result[key] = value;
    }
    return result;
}

NSData *LPReadCover(NSString *path) {
    std::lock_guard<std::mutex> guard(tagMutex);
    TagLib::FileRef file(path.fileSystemRepresentation);
    if (!usable(file)) return nil;
    auto pictures = file.complexProperties("PICTURE");
    if (pictures.isEmpty()) return nil;
    const auto *chosen = &pictures.front();
    for (const auto &picture : pictures) {
        if (picture.value("pictureType").toString() == "Front Cover") {
            chosen = &picture;
            break;
        }
    }
    auto bytes = chosen->value("data").toByteVector();
    return [NSData dataWithBytes:bytes.data() length:bytes.size()];
}

BOOL LPWriteTags(NSString *path, NSDictionary<NSString *, NSString *> *patch,
                 BOOL changeCover, NSData *cover, NSString *mime) {
    std::lock_guard<std::mutex> guard(tagMutex);
    TagLib::FileRef file(path.fileSystemRepresentation);
    if (!usable(file)) return NO;
    if (patch.count) {
        auto tags = file.properties();
        for (NSString *key in patch) {
            TagLib::String field(key.UTF8String, TagLib::String::UTF8);
            NSString *value = patch[key];
            if (value.length) tags.replace(field, TagLib::String(value.UTF8String, TagLib::String::UTF8));
            else tags.erase(field);
        }
        auto rejected = file.setProperties(tags);
        for (NSString *key in patch)
            if (rejected.contains(key.UTF8String)) return NO;
    }
    if (changeCover) {
        TagLib::List<TagLib::VariantMap> pictures;
        if (cover) {
            TagLib::VariantMap picture;
            picture.insert("data", TagLib::ByteVector(static_cast<const char *>(cover.bytes), (unsigned)cover.length));
            picture.insert("mimeType", TagLib::String(mime.UTF8String));
            picture.insert("pictureType", TagLib::String("Front Cover"));
            pictures.append(picture);
        }
        if (!file.setComplexProperties("PICTURE", pictures)) return NO;
    }
    return (!changeCover && !patch.count) || file.save();
}
