// Prints the installer catalogue (an NSArchiver typedstream) as text. Usage: catalog Archive.plist
#import <Foundation/Foundation.h>
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
int main(int c,char**v){@autoreleasepool{
 id r=[NSUnarchiver unarchiveObjectWithFile:@(v[1])];
 [[r description] writeToFile:@(v[2]) atomically:YES encoding:NSUTF8StringEncoding error:nil];
 NSError*e=nil; NSData*d=[NSPropertyListSerialization dataWithPropertyList:r format:NSPropertyListXMLFormat_v1_0 options:0 error:&e];
 if(d)[d writeToFile:[@(v[2]) stringByAppendingString:@".xml"] atomically:YES]; else NSLog(@"%@",e);
}}
