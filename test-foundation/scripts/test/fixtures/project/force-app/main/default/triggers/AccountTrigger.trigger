trigger AccountTrigger on Account (before insert, after update) { AccountService.label(null); }
